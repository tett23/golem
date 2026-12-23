-- | Source-level checks for the PDF targets (root ADR 0516).
module Golem.Eval.PdfStatic (pdfSourceDiagnostics) where

import Control.Applicative ((<|>))
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, mapMaybe)
import Data.Text (Text)
import Golem.Eval.File.Block (isBreakCommand, receivesNextStyle)
import Golem.Eval.File.Context (Overrides, Space (..), callsBuiltin)
import Golem.Eval.File.Text (paragraphBlocks, paragraphPartsWritten)
import Golem.Eval.Settings (fileHeader, fileSettings, fileStyles, localValue)
import Golem.Parser.AST qualified as A
import Golem.Parser.SourceSettings (SourceSettings, sourceKeys)
import Golem.Project.Style.Checks (fitCharacters)
import Golem.Project.Style.Local (paraStyleWith, withLocalStyles)
import Golem.Project.Style.Types
import Golem.Syntax

data BlockContext = BlockContext
  { bcTop :: !Bool,
    bcFlow :: !Bool,
    bcFit :: !Bool
  }

data InlineContext = InlineContext
  { icFlow :: !(Maybe Bool),
    icFit :: !Bool,
    icRubyBase :: !(Maybe Bool)
  }

{- | Only the written, built-in calls have source-level diagnostics.
The PDF pass still inspects IR produced by functions, plugins and spreads.
-}
pdfSourceDiagnostics :: Style -> SourceSettings -> Overrides -> A.File -> [Diagnostic]
pdfSourceDiagnostics global defaults overrides (A.File _ sourceBlocks) =
  walkSequence Nothing (paragraphBlocks source blocks)
  where
    (header, blocks) = fileHeader sourceBlocks
    source = fst (fileSettings sourceKeys defaults header)
    style = withLocalStyles global (fst (fileStyles global header))
    walkSequence _ [] = []
    walkSequence next (b@(A.Located sp _) : bs) =
      let inherited = paraStyle style (if receivesNextStyle (builtin BlockSpace sp) b then next else Nothing)
          fits = isJust (inherited >>= fitCharacters)
          next' = maybe next (>>= psNextStyle) (lastParagraph inherited b)
       in walkBlock (BlockContext True True fits) b <> walkSequence next' bs
    -- The last written paragraph or heading of a block determines the style
    -- of the next implicit paragraph. A setting that emits nothing leaves it
    -- alone. Layout still checks the styles selected by generated blocks.
    lastParagraph inherited lb@(A.Located sp b) = case b of
      _ | Just _ <- paragraphPartsWritten lb -> Just inherited
      A.Paragraph _ -> Just inherited
      A.Heading level _ -> Just (headingParaStyle style level)
      A.SetVar {} -> Nothing
      A.Fenced _ body -> lastOf inherited body
      A.Quoted body -> lastOf inherited body
      A.ProseFence body -> lastOf inherited body
      A.Attributed commands target -> lastInRow inherited commands target
      A.BlockCommand (A.Located _ name) args _ body
        | builtin BlockSpace sp name,
          name == "style" ->
            lastOf (writtenStyle args) body
        | builtin BlockSpace sp name,
          name == "lang" ->
            lastOf inherited body
        | builtin BlockSpace sp name,
          name `elem` ["import", "set", "note", "endnote"] ->
            Nothing
      _ -> Just Nothing
    lastOf inherited = foldr (\b later -> later <|> lastParagraph inherited b) Nothing
    lastInRow inherited [] = (>>= lastParagraph inherited)
    lastInRow inherited (command@(A.Located sp (A.BlockCommand (A.Located _ name) args _ body)) : rest)
      | isBreakCommand (builtin BlockSpace sp) command =
          \target -> lastInRow inherited rest target <|> Just Nothing
      | name == "set",
        isJust (A.contentVariableName args) =
          const Nothing
      | builtin BlockSpace sp name,
        name == "style" =
          let styled = writtenStyle args
           in \target -> lastInRow styled rest target <|> lastOf styled body
      | builtin BlockSpace sp name,
        name `elem` ["figure", "frame", "path", "listing"] =
          const (Just Nothing)
    lastInRow inherited (_ : rest) = lastInRow inherited rest
    vertical = styleVertical style
    columns = styleColumnCount style
    hasSide = isJust (stSidenotes style)
    builtin space sp name = callsBuiltin overrides space name (spanStart sp)
    walkBlock context lb@(A.Located sp block) = case block of
      _ | Just parts <- paragraphPartsWritten lb -> concatMap (walkBlock context) parts
      A.Paragraph inlines -> walkInlines (InlineContext (Just (bcFlow context)) (bcTop context && bcFit context) (Just False)) inlines
      A.Heading level inlines ->
        walkInlines
          (InlineContext (Just (bcFlow context)) (isJust (headingParaStyle style level >>= fitCharacters)) (Just False))
          inlines
      A.BulletList items -> concatMap (concatMap (walkBlock nested)) items
      A.OrderedList items -> concatMap (concatMap (walkBlock nested)) items
      A.DefList groups ->
        concat
          [ walkInlines (InlineContext (Just (bcFlow context)) False (Just False)) (concat terms) <> concatMap (walkBlock nested) (concat body)
          | A.DefGroup terms body <- groups
          ]
      A.Table _ headers rows ->
        concatMap (walkInlines (InlineContext (Just (bcFlow context)) False (Just False))) (headers <> concat rows)
      A.Attributed commands target -> walkRow context commands target
      -- caption= of a tikz fence (root ADR 0782), as the @caption of a fence
      A.CodeBlock _ args _ ->
        walkInlines (InlineContext (Just (bcFlow context)) False Nothing) (concat [is | A.Located _ (A.Keyword _ (A.CaptionArg is)) <- args])
      A.Fenced _ body -> concatMap (walkBlock context) body
      A.Quoted body -> concatMap (walkBlock context) body
      A.ProseFence body -> concatMap (walkBlock context) body
      A.BlockCommand (A.Located _ name) args _ body
        | builtin BlockSpace sp name,
          name /= "set" ->
            blockChecks sp name args <> concatMap (walkBlock (bodyContext context name args)) body
      _ -> []
      where
        nested = context {bcTop = False, bcFit = False}
    walkRow context [] target = foldMap (walkBlock context) target
    walkRow context (command@(A.Located sp b) : rest) target =
      walkBlock context command <> case b of
        A.BlockCommand (A.Located _ name) args _ _
          -- The body defines a content variable. Only a resolved use
          -- makes it an output block (root ADR 0531).
          | name == "set",
            isJust (A.contentVariableName args) ->
              []
          | builtin BlockSpace sp name,
            name == "caption" ->
              captionFindings context target args <> walkRow context rest target
          | builtin BlockSpace sp name ->
              let next = bodyContext context name args
               in if name == "figure"
                    then case (rest, target) of
                      ([], Just (A.Located _ (A.Fenced _ _))) -> walkRow next rest target
                      _ -> walkRow context rest target
                    else walkRow next rest target
        _ -> walkRow context rest target
    captionFindings context target args = case A.locValue <$> target of
      Just A.Table {} -> caption (Just False)
      Just A.CodeBlock {} -> caption Nothing
      _ -> []
      where
        caption ruby = walkInlines (InlineContext (Just (bcFlow context)) False ruby) (mapMaybe commandArgument args)
    bodyContext context name args = case name of
      "style" -> context {bcFit = isJust (writtenStyle args >>= fitCharacters)}
      "figure" -> BlockContext False False False
      "note" -> BlockContext False False False
      "endnote" -> BlockContext False False False
      "frame" -> BlockContext False (bcFlow context) False
      _ -> context
    writtenStyle args = case positionalTexts args of
      [Just name] ->
        let fields = [(k, v) | A.Located _ (A.Keyword (A.Located _ k) arg) <- args, Just v <- [localValue arg]]
         in paraStyleWith style (Just name) fields
      _ -> Nothing
    blockChecks sp "figure" args =
      [ diagnostic "G07026" Error sp "段組みの版面では図版を回り込ませられません。wrap を外すか、columns を 1 にしてください"
      | columns > 1,
        [arg] <- [[v | A.Located _ (A.Keyword (A.Located _ "wrap") v) <- args]],
        Just side <- [writtenText arg],
        side `elem` ["start", "end"]
      ]
    blockChecks sp "frame" args =
      [ diagnostic "G07137" Error sp ("@frame のフレームには wrap = \"around\" を使えません: " <> name)
      | Just name : _ <- [positionalTexts args],
        Just d <- [Map.lookup name (stFrames style)],
        frWrap d == FrameWrapAround
      ]
    blockChecks _ _ _ = []
    walkInlines context = concatMap (walkInline context)
    walkInline context (A.Located sp (A.Command (A.Located _ name) _ slots))
      | builtin InlineSpace sp name = case name of
          "sidenote" ->
            concatMap (`sideFinding` sp) (icFlow context)
              <> inner (noteContents (if vertical then Nothing else icFlow context))
          "note" -> inner (noteContents (False <$ icFlow context))
          "endnote" -> inner (noteContents (False <$ icFlow context))
          "ruby" ->
            let base = if icRubyBase context == Just False then Just True else Nothing
             in inner (InlineContext Nothing False base)
          "kenten"
            | icRubyBase context == Just True -> [notice "G07045" sp "ルビの親文字の圏点は PDF では描きません"]
          "fill"
            | icFit context -> [diagnostic "G07147" Error sp "fit-characters の段落には fill を置けません"]
          "distribute" -> inner (context {icFit = False})
          "link" -> inner (context {icFlow = Nothing})
          "lang" ->
            inner (context {icFlow = if vertical then icFlow context else Nothing, icRubyBase = Nothing})
          _
            | name `elem` ["strong", "bold", "italic", "kenten", "color", "style"] -> inner context
          _ -> []
      where
        inner next = concatMap (walkInlines next) slots
        noteContents flow = InlineContext flow False (False <$ icRubyBase context)
    walkInline _ _ = []
    sideFinding flowing sp
      | vertical = [diagnostic "G07032" Error sp "縦組みの版面では傍注を使えません。脚注に替えてください"]
      | not hasSide = [diagnostic "G07034" Error sp "傍注の領域（style.toml の [sidenotes]）のない版面では傍注を使えません"]
      | not flowing = [diagnostic "G07035" Error sp "PDF では、脚注の本文と図版のキャプションの中に傍注を置けません"]
      | otherwise = []

commandArgument :: A.Located A.Argument -> Maybe (A.Located A.Inline)
commandArgument (A.Located _ arg) = case arg of
  A.Positional (A.CommandArg value) -> Just value
  A.Keyword _ (A.CommandArg value) -> Just value
  _ -> Nothing

positionalTexts :: [A.Located A.Argument] -> [Maybe Text]
positionalTexts = concatMap $ \(A.Located _ arg) -> case arg of
  A.Positional value -> [writtenText value]
  A.SplatPositional _ -> [Nothing]
  _ -> []

writtenText :: A.ArgValue -> Maybe Text
writtenText (A.Word name) = Just name
writtenText (A.StringLit name) = Just name
writtenText _ = Nothing
