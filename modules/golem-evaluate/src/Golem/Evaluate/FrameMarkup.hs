{- | The markup of the frames of master pages (root ADR 0809): each value of
@markup@ of @[frames.<name>]@ read as a paragraph of the project, and the
check that the folio and the running head a master page leaves to its frames
are in the markup of one of them.
-}
module Golem.Evaluate.FrameMarkup
  ( readFrameMarkups,
  )
where

import Control.Applicative ((<|>))
import Data.Foldable (toList)
import Data.Functor.Identity (Identity (..))
import Data.List (nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble.FrameMarkup (FrameMarkupInlines (..), FrameSlot (..), MarkupInlines (..))
import Golem.Doc.IR
import Golem.Doc.Made (traverseSpans)
import Golem.Eval.Builtin (BuiltinInline (..), parseBuiltin, pluginCommandName)
import Golem.Eval.File.Block (evalFile)
import Golem.Eval.File.Context (EvalContext (..), EvalResult (..), PluginCommand (..), PluginHook (..), noPlugins)
import Golem.Parser (ParserOptions, parseMarkupWith)
import Golem.Parser.AST qualified as A
import Golem.Parser.Read (checkText)
import Golem.Project (manifestValueSpan)
import Golem.Project.Style.Types (FrameDef (..), FrameMarkup (..), MasterDef (..), MasterPlace (..), ParaStyleDef (..), RunningHeadDef (..), Style (..))
import Golem.Syntax

-- | One value of markup: its place in style.toml, the slots written in it, and its inlines, or nothing after an error.
data ReadMarkup = ReadMarkup
  { rmSite :: !SrcSpan,
    rmSlots :: !(Set FrameSlot),
    rmInlines :: !(Maybe MarkupInlines)
  }

{- | The markup of the frames of style.toml, given as the context of its file
and its text, and the diagnostics: of each markup at its value, then those
of the master pages.
-}
readFrameMarkups :: ParserOptions -> EvalContext -> Text -> ([Diagnostic], Map Text FrameMarkupInlines)
readFrameMarkups opts ctx styleText = (concatMap fst (Map.elems frames) <> slotDiagnostics siteAt style (Map.map snd frames), Map.mapMaybe (evaluated . snd) frames)
  where
    style = ctxStyle ctx
    siteAt = manifestValueSpan (ctxFile ctx) styleText
    frames = Map.mapWithKey frame (Map.mapMaybe frMarkup (stFrames style))
    -- the pair of the odd and the even pages
    frame name (FrameMarkup odd' even') = case (side "odd", side "even") of
      (Just oddSite, Just evenSite) ->
        let (ds, o) = one oddSite odd'
            (ds', e) = one evenSite even'
         in (ds <> ds', (o, e))
      _ -> let (ds, both) = one (fromMaybe (mkSpan (ctxFile ctx) 0 0) (siteAt ["frames", name, "markup"])) odd' in (ds, (both, both))
      where
        side key = siteAt ["frames", name, "markup", key]
        one = readMarkup opts ctx name
    evaluated (o, e) = FrameMarkupInlines <$> rmInlines o <*> rmInlines e

{- | A markup read as the only paragraph of an empty source. As for the markup
of the bibliography (root ADR 0790), the rules that style the body by
themselves do not reach it, nor do the commands of the plugins and of .emet.
-}
readMarkup :: ParserOptions -> EvalContext -> Text -> SrcSpan -> Text -> ([Diagnostic], ReadMarkup)
readMarkup opts ctx name site source
  | any isError syntax = failed syntax
  | otherwise = case blocks of
      [] -> (told syntax, ReadMarkup site slots (Just (MarkupInlines [] Map.empty)))
      [A.Located _ (A.Paragraph is)]
        | ds@(_ : _) <- concatMap (refused hook False) is -> failed [refusal sp what | (sp, what) <- ds]
        | any isError found -> failed found
        | [Paragraph Nothing inlines] <- map blockBody (docBlocks (erDocument result)) -> (told (syntax <> found), ReadMarkup site slots (Just (MarkupInlines (placed inlines) (slotSpans is))))
      _ -> failed [refusal site "段落一つのほかのもの"]
  where
    (file@(A.File _ blocks), _, parsed) = parseMarkupWith opts (ctxFile ctx) source
    syntax = checkText (ctxFile ctx) source <> parsed
    hook = ctxPlugins ctx
    result = evalFile ctx {ctxPlugins = slotHook (phFailed hook), ctxStyle = plainStyle (ctxStyle ctx)} file
    found = erDiagnostics result
    plainStyle style = style {stParaStyles = Map.map (\d -> d {psRegexStyles = Nothing, psInitialStyle = Nothing}) (stParaStyles style)}
    slots = Set.fromList (concat [toList (slotSpans is) | A.Located _ (A.Paragraph is) <- blocks])
    failed ds = (told (filter isError ds), ReadMarkup site slots Nothing)
    -- a diagnostic of the markup, at its value in style.toml
    told ds = nub [d {diagSpan = site, diagRelated = [], diagFixes = [], diagMessage = "フレーム " <> name <> " の markup: " <> diagMessage d} | d <- ds]
    refusal sp what = diagnostic "G02356" Error sp (what <> "は書けません")
    -- the inlines at the place of the markup, but the slots, whose spans name them
    placed inlines = case runIdentity (traverseSpans (\sp -> Identity (if Map.member sp named then sp else site)) (Document (ctxFile ctx) [Block site Nothing Nothing (Paragraph Nothing inlines)])) of
      Document _ [Block _ _ _ (Paragraph _ is)] -> is
      _ -> inlines
      where
        named = Map.unions [slotSpans is | A.Located _ (A.Paragraph is) <- blocks]

slotName :: FrameSlot -> Text
slotName = \case
  SlotFolio -> "folio"
  SlotRunningHead -> "running-head"

slotOf :: Text -> Maybe FrameSlot
slotOf name = listToMaybe [s | s <- [minBound .. maxBound], slotName s == name]

-- | The slots written in inlines, at any depth, by their places.
slotSpans :: [A.Located A.Inline] -> Map SrcSpan FrameSlot
slotSpans = foldMap $ \(A.Located sp i) -> case i of
  A.Command (A.Located _ name) _ slots
    | Just s <- slotOf name -> Map.singleton sp s
    | otherwise -> foldMap slotSpans slots
  _ -> Map.empty

{- | The slots as the only commands of plugins there are: each a 'LineBreak'
at its place. The plugins failed when those of the project did.
-}
slotHook :: Bool -> PluginHook
slotHook pluginsFailed = noPlugins {phCommands = Map.fromList (mapMaybe command [minBound .. maxBound]), phFailed = pluginsFailed}
  where
    command s = (,PluginCommand (call s)) <$> pluginCommandName (slotName s)
    call s _ slots sp
      | null slots = Right ([LineBreak sp], [])
      | otherwise = Left [diagnostic "G02038" Error sp (slotName s <> " は散文スロットを取りません")]

-- | How a built-in command may be in a markup.
data MarkupUse
  = -- | with the slots inside it
    AroundSlots
  | -- | without the slots inside it
    WithoutSlots
  | -- | not at all: it means one place of the document, or a line
    NotInMarkup

markupUse :: BuiltinInline -> MarkupUse
markupUse = \case
  BStyle -> AroundSlots
  BStrong -> AroundSlots
  BBold -> AroundSlots
  BItalic -> AroundSlots
  BCode -> AroundSlots
  BColor -> AroundSlots
  BKenten -> AroundSlots
  BLang -> AroundSlots
  BOutline -> AroundSlots
  BOtFeatures -> AroundSlots
  BFontAxes -> AroundSlots
  BFontFallback -> AroundSlots
  BRuby -> WithoutSlots
  BWarichu -> WithoutSlots
  BUpright -> WithoutSlots
  BTcy -> WithoutSlots
  BNumberText -> WithoutSlots
  BDakuten -> WithoutSlots
  BIvs -> WithoutSlots
  BCid -> WithoutSlots
  BQuote -> WithoutSlots
  BShy -> WithoutSlots
  BDistribute -> WithoutSlots
  BAki -> WithoutSlots
  BFill -> WithoutSlots
  BKern -> WithoutSlots
  BRefNumber -> NotInMarkup
  BRefTitle -> NotInMarkup
  BRefPage -> NotInMarkup
  BCite -> NotInMarkup
  BCites -> NotInMarkup
  BIndex -> NotInMarkup
  BNote -> NotInMarkup
  BSidenote -> NotInMarkup
  BEndnote -> NotInMarkup
  BLink -> NotInMarkup
  BMath -> NotInMarkup
  BUnconverted -> NotInMarkup
  BHide -> NotInMarkup
  BBr -> NotInMarkup
  BJoinLeft -> NotInMarkup
  BJoinUp -> NotInMarkup

{- | What a markup may not have (G02356), each with its place and its name.
The second argument is whether the inline is in a command that takes no slot.
A name that is no command is left to the evaluation, which reports it as in a
manuscript.
-}
refused :: PluginHook -> Bool -> A.Located A.Inline -> [(SrcSpan, Text)]
refused hook inside (A.Located sp i) = case i of
  A.Text _ -> []
  A.Escaped _ -> []
  A.SoftBreak -> []
  A.ErrorInline -> []
  A.HardBreak -> [(sp, "強制改行")]
  A.Expr _ -> [(sp, "式")]
  A.ProofComment _ -> [(sp, "校正のコメント")]
  A.MathInline _ -> [(sp, "数式")]
  A.TikzInline {} -> [(sp, "TikZ の図")]
  A.Command (A.Located _ name) args slots
    | Just s <- slotOf name ->
        [(sp, "ほかのコマンドの中の [" <> slotName s <> "] ") | inside]
          <> [(sp, "[" <> slotName s <> "] の引数") | not (null args)]
    | Just b <- parseBuiltin name -> case markupUse b of
        NotInMarkup -> [(sp, "[" <> name <> "] ")]
        AroundSlots -> concatMap argument args <> concatMap (concatMap (refused hook inside)) slots
        WithoutSlots -> concatMap argument args <> concatMap (concatMap (refused hook True)) slots
    | T.any (== '.') name || maybe False (`Map.member` phCommands hook) (pluginCommandName name) -> [(sp, "プラグインか .emet のコマンド [" <> name <> "] ")]
    | otherwise -> []
  where
    argument (A.Located asp a) = case a of
      A.Positional v -> value asp v
      A.Keyword _ v -> value asp v
      A.SplatPositional _ -> [(asp, "式")]
      A.SplatKeyword _ -> [(asp, "式")]
    value asp = \case
      A.Word _ -> []
      A.StringLit _ -> []
      -- a name written as a symbol is no expression to evaluate
      A.ExprArg (A.Located _ (A.ESymbol _)) -> []
      A.ExprArg _ -> [(asp, "式")]
      A.CommandArg c -> refused hook True c
      A.CaptionArg is -> concatMap (refused hook True) is
      A.ProseArg _ is _ -> concatMap (refused hook True) is

{- | G03437 and G03438 of the master pages, each with what it takes over from
its parents: a slot in the markup of a frame whose folio or running head is
not left to the frames, at the first markup that has it; and a folio or a
running head left to the frames that no markup has, at its position. A child
does not say again what its parent says of the same slot, and a markup with
errors says nothing of a slot it lacks.
-}
slotDiagnostics :: ([Text] -> Maybe SrcSpan) -> Style -> Map Text (ReadMarkup, ReadMarkup) -> [Diagnostic]
slotDiagnostics siteAt style frames =
  [ d
  | (name, md) <- Map.toList (stMasters style),
    slot <- [minBound .. maxBound],
    Just (code, d) <- [problem name md slot],
    not (parentSays code slot md)
  ]
  where
    parentSays code slot md = case mdBasedOn md >>= \p -> (p,) <$> Map.lookup p (stMasters style) of
      Just (p, parent) -> (fst <$> problem p parent slot) == Just code
      Nothing -> False
    problem :: Text -> MasterDef -> FrameSlot -> Maybe (Text, Diagnostic)
    problem name md slot
      | Just m <- withSlot, place /= Just PlaceInFrame = Just ("G03437", (diagnostic "G03437" Error (rmSite m) (unpaired (isNothing place))) {diagRelated = [(sp, "今の position") | Just sp <- [positionSite name slot]]})
      | isNothing withSlot, place == Just PlaceInFrame, all (isJust . rmInlines) markups = Just ("G03438", diagnostic "G03438" Error (fromMaybe (rmSiteOf name) (positionSite name slot)) unused)
      | otherwise = Nothing
      where
        markups = concat [[o, e] | n <- mdFrames md, Just (o, e) <- [Map.lookup n frames]]
        withSlot = listToMaybe [m | m <- markups, slot `Set.member` rmSlots m]
        place = placeOf slot md
        key = slotName slot
        unpaired missing
          | missing = "markup に [" <> key <> "] がありますが、マスター " <> name <> " に " <> key <> " がありません。" <> key <> " に position = \"frame\" を書きます"
          | otherwise = "markup に [" <> key <> "] がありますが、マスター " <> name <> " の " <> key <> " の position が \"frame\" ではありません"
        unused = "マスター " <> name <> " の " <> key <> " の position は \"frame\" ですが、frames のどのフレームの markup にも [" <> key <> "] がありません"
    rmSiteOf name = fromMaybe (mkSpan (FileId 0) 0 0) (siteAt ["masters", name])
    placeOf slot md = case slot of
      SlotFolio -> fst <$> mdFolio md
      SlotRunningHead -> rhPosition <$> mdRunningHead md
    -- where the position is written: in the master page or the nearest parent that writes the key
    positionSite name slot =
      siteAt ["masters", name, slotName slot, "position"]
        <|> (Map.lookup name (stMasterDefs style) >>= mdBasedOn >>= \p -> positionSite p slot)
