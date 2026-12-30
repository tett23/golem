{- | The markup of the bibliography (root ADR 0790): the formulas written in
@custom.golem@ of the items of CSL-JSON, read as a paragraph of the project
and joined with the records.
-}
module Golem.Evaluate.BibliographyMarkup
  ( LoadedBibliography (..),
    joinBibliography,
    readBibliographyMarkup,
    markupDocuments,
  )
where

import Data.List (nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble.Plain (inlineText)
import Golem.Bibliography (ceId)
import Golem.Bibliography.Csl
import Golem.Doc.IR
import Golem.Doc.Made (withPlace)
import Golem.Doc.Plain (deferredInline, placedInline, unlikeText)
import Golem.Eval.File.Block (evalFile)
import Golem.Eval.File.Context (EvalContext (..), EvalResult (..), PluginHook (..), noPlugins)
import Golem.Parser (ParserOptions, parseMarkupWith)
import Golem.Parser.AST qualified as A
import Golem.Parser.Read (checkText)
import Golem.Project.Style.Types (ParaStyleDef (..), Style (..))
import Golem.Syntax

-- | One file of the bibliography: its place in manifest.toml, its path, and its items by index, or why it is not read.
data LoadedBibliography = LoadedBibliography
  { lbSite :: !SrcSpan,
    lbPath :: !FilePath,
    lbItems :: !(Either Diagnostic [(Int, CslRecord Inline)])
  }

{- | The records of the files by their ids, with the diagnostics of the files
in order. A later item takes the place of an earlier one of its id, and an
item of markup alone adds its markup to it. The markup of every item is
read, whether it is cited or not. The reader takes the place of the file and
the source of a markup, and gives its warnings and its inlines, or its errors.
-}
joinBibliography :: (SrcSpan -> Text -> Either [Diagnostic] ([Diagnostic], [Inline])) -> [LoadedBibliography] -> ([Diagnostic], Map Text (CslRecord Inline))
joinBibliography readMarkup files = (reverse diagnostics, records)
  where
    (_, diagnostics, records) = foldl' file (True, [], Map.empty) files
    file (complete, ds, known) loaded = case lbItems loaded of
      Left d -> (False, d : ds, known)
      Right items -> let (ds', known') = foldl' (item complete loaded) (ds, known) items in (complete, ds', known')
    item complete loaded (ds, known) (index, record)
      | not (isSupplement record) = joined record
      | Just base <- Map.lookup key known = joined base
      -- the item may be in a file that was not read
      | complete = (at "G03434" Error "式を足す先の項目がありません" "" (Just ("前に id が " <> key <> " の項目を書きます")) : ds, known)
      | otherwise = (ds, known)
      where
        key = ceId (recordEntry record)
        joined base =
          let (ds', base') = foldl' markup (ds, base) (writtenMarkup base record)
           in (ds', Map.insert key base' known)
        markup (es, base) = \case
          Left (pointer, problem) -> (at "G03432" Error "参考文献の式を書けません" pointer (Just (problemMessage problem)) : es, base)
          Right written -> case readMarkup (lbSite loaded) (wmSource written) of
            Left causes -> (reverse [at "G03431" Error "参考文献の式を読めません" (wmPointer written) (Just (causeText d)) | d <- nub causes] <> es, base)
            Right (warnings, inlines)
              | any unlikeText inlines || foldMap inlineText inlines == wmStandard written -> (told <> es, set (Just inlines))
              | otherwise ->
                  (at "G03433" Warning "参考文献の式の字が標準の欄と違うので、標準の欄の字を組みます" (wmPointer written) (Just ("式は「" <> foldMap inlineText inlines <> "」、標準の欄は「" <> wmStandard written <> "」です")) : told <> es, set Nothing)
              where
                -- a warning of the markup keeps its code
                told = reverse [d {diagSpan = lbSite loaded, diagRelated = [], diagMessage = place (wmPointer written) <> ": " <> diagMessage d} | d <- nub warnings]
                set inlines' = setRecordMarkup (wmField written) inlines' base
        place pointer = T.pack (lbPath loaded) <> "（/" <> T.pack (show index) <> pointer <> "）"
        at code severity what pointer why = diagnostic code severity (lbSite loaded) (what <> ": " <> place pointer <> maybe "" (": " <>) why)
    causeText d = case diagCode d of
      DiagnosticCode "" -> diagMessage d
      DiagnosticCode code -> code <> " " <> diagMessage d
    problemMessage = \case
      MarkupNoField -> "式を書ける欄ではありません"
      MarkupNotText -> "式は文字列で書きます"
      MarkupNoStandard -> "標準の欄に字がありません"

{- | The markup of a field, read as the only paragraph of an empty source of
the project. The rules that style the body by themselves (the filters, the
regex styles and the style of the first character) do not reach the
bibliography. The inlines have the place of the file in manifest.toml.
-}
readBibliographyMarkup :: ParserOptions -> EvalContext -> SrcSpan -> Text -> Either [Diagnostic] ([Diagnostic], [Inline])
readBibliographyMarkup opts ctx site source
  | any isError syntax = Left (filter isError syntax)
  | any isError evaluated = Left (filter isError evaluated)
  | otherwise = case (blocks, map blockBody (docBlocks (erDocument result))) of
      ([], []) -> Right (syntax, [])
      ([A.Located _ (A.Paragraph _)], [Paragraph Nothing inlines])
        | any placedInline inlines -> bad "参考文献の式には、注、索引の印、引用、相互参照、改行を書けません"
        | any deferredInline inlines -> bad "参考文献の式には、本の番号で決まる値を書けません"
        | otherwise -> Right (syntax <> evaluated, withPlace site inlines)
      _ -> bad "参考文献の式は一つの段落の文で書きます"
  where
    (file@(A.File _ blocks), _, parsed) = parseMarkupWith opts (ctxFile ctx) source
    syntax = checkText (ctxFile ctx) source <> parsed
    result = evalFile ctx {ctxPlugins = (ctxPlugins ctx) {phApplyFilters = phApplyFilters noPlugins}, ctxStyle = plainStyle (ctxStyle ctx)} file
    evaluated = erDiagnostics result
    plainStyle style = style {stParaStyles = Map.map (\d -> d {psRegexStyles = Nothing, psInitialStyle = Nothing}) (stParaStyles style)}
    bad message = Left [diagnostic "" Error site message]

{- | The markup of the records of some ids as documents that no output sets,
in which the fonts and the pictures the book needs are looked for. The ids
are not asked for when no record has markup: they take a walk over the book.
-}
markupDocuments :: FileId -> [Text] -> Map Text (CslRecord Inline) -> [Document]
markupDocuments fid keys records
  | Map.null marked || null texts = []
  | otherwise = [Document fid [Block (mkSpan fid 0 0) Nothing Nothing (Paragraph Nothing is) | is <- texts]]
  where
    marked = Map.filter (not . null . recordMarkups) records
    texts = concat [recordMarkups record | key <- keys, Just record <- [Map.lookup key marked]]
