{- | Checks applied to IR that crossed a trust boundary (plugin output):
the invariants that the Haskell types guarantee internally.
-}
module Golem.Doc.Validate
  ( validateInlines,
    validateDocument,
    inlineSpan,
    validateBlocks,
    validateCommandBlocks,
    pathErrors,
    captionErrors,
    linkErrors,
    langErrors,
    langTagMessage,
  )
where

import Data.Char (isAsciiLower, isDigit, isSpace)
import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Ratio (denominator, numerator)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Doc.Paragraph
import Golem.Doc.Plain (placedInline)
import Golem.Doc.Url
import Golem.Length (Sp (..))
import Golem.Syntax.LanguageTag (isLanguageTag)
import Golem.Syntax.OpenType (isFeatureTag, parseFeature)
import Golem.Syntax.Span
import Golem.Unicode.Grapheme (graphemeClusters)

{- | @fileSize@ gives the byte length of each known file. @allowed@ are the
deferred expressions present in the request; output may only repeat them.
-}
validateInlines :: (FileId -> Maybe Int) -> [DeferredExpr] -> [Inline] -> [Text]
validateInlines fileSize allowed is = map snd (concatMap (inlineErrors fileSize allowed) is) <> breakErrors False is

{- | The errors of a document, each at the node it is of (root ADR 0609):
an error of a block at the block, one of an inline at the inline.
-}
validateDocument :: (FileId -> Maybe Int) -> [DeferredExpr] -> Document -> [(SrcSpan, Text)]
validateDocument fileSize allowed (Document _ bs) = blocksAt fileSize allowed True bs

{- | The blocks a block command puts out (docs/adr/0122): not at the top of
a document, since a block command may stand in a list item, so no forced
break, page control or blank lines.
-}
validateBlocks :: (FileId -> Maybe Int) -> [DeferredExpr] -> [Block] -> [Text]
validateBlocks fileSize allowed = map snd . blocksAt fileSize allowed False

{- | The paths in the number form among the blocks a plugin or Emet gives
back (root ADR 0525): a number the table of the shapes of the file does
not have (@known@, the numbers of what came in with the request), and
the second and later of the same number, are errors. The paths in the
declaration form are checked as @path when Golem takes them.
-}
pathErrors :: [Int] -> [Block] -> [Text]
pathErrors known bs =
  ["原稿の形の表にないパスの番号です: " <> T.pack (show n) | n <- ns, n `notElem` known]
    <> ["同じ番号のパスが二つあります: " <> T.pack (show n) | (i, n) <- zip [0 :: Int ..] ns, n `elem` take i ns]
  where
    ns = pathNumbers bs

-- | A command result may contain a separator at its outermost level.
validateCommandBlocks :: (FileId -> Maybe Int) -> [DeferredExpr] -> [Block] -> [Text]
validateCommandBlocks fileSize allowed = concatMap $ \b -> case blockBody b of
  Separator _ -> map snd (validateDocument fileSize allowed (Document (spanFile (blockSpan b)) [b]))
  _ -> validateBlocks fileSize allowed [b]

blocksAt :: (FileId -> Maybe Int) -> [DeferredExpr] -> Bool -> [Block] -> [(SrcSpan, Text)]
blocksAt fileSize allowed top0 = concatMap (blockAt top0)
  where
    blockErrors = blockAt False
    -- a forced break stands only at the top of a document, without a label (docs/adr ADR 0017)
    blockAt top (Block sp lbl lang body) =
      at (spanErrors fileSize sp <> langTagErrors lang) <> case body of
        ForcedBreak _ ->
          at $
            ["改ページは文書の最上位にだけ置けます" | not top]
              <> ["改ページはラベルを持てません" | Just _ <- [lbl]]
        -- a page control likewise, with a valid count (docs/adr ADR 0030)
        PageControl c ->
          at $
            ["改ページの制御は文書の最上位にだけ置けます" | not top]
              <> ["改ページの制御はラベルを持てません" | Just _ <- [lbl]]
              <> case c of
                NeedLines n | n < 1 -> ["@need-lines の行数は 1 以上です"]
                AdjustLines 0 -> ["@page-lines の増減は 0 でない整数です"]
                ColumnSwitch (Just name) | not (frameName name) -> ["段組みの名前は英小文字で始まり、英小文字、数字、- だけからなります: " <> name]
                _ -> []
        -- blank lines likewise, at least one (docs/adr ADR 0046)
        BlankLines n ->
          at $
            ["行アキは文書の最上位にだけ置けます" | not top]
              <> ["行アキはラベルを持てません" | Just _ <- [lbl]]
              <> ["行アキの行数は 1 以上です" | n < 1]
        Separator name ->
          at $
            ["区切りは文書の最上位にだけ置けます" | not top]
              <> ["区切りはラベルを持てません" | isJust lbl]
              <> ["区切りは言語を持てません" | isJust lang]
              <> ["区切りの名前は空にできません" | T.null name]
        -- the body of a table of contents holds what may stand where the table does (root ADR 0850)
        TocBlock depth bs ->
          at ["目次の深さが範囲外です: " <> T.pack (show depth) | depth < 1 || depth > 6]
            <> concatMap (blockAt top) bs
        _ -> bodyErrors body
      where
        at = map (sp,)
        inl is = concatMap (inlineErrors fileSize allowed) is <> at (breakErrors False is)
        cell is
          | cellJoin is /= CellContent = []
          | otherwise = concatMap (inlineErrors fileSize allowed) is <> at (breakErrors True is)
        bodyErrors = \case
          Paragraph st is ->
            at (["段落スタイル body は null で表します" | st == Just "body"] <> styleRefErrors st)
              <> paragraphInlines is
          Heading l a is ->
            at ["見出しの階層が範囲外です: " <> T.pack (show l) | l < 1 || l > 6]
              <> maybe [] inl (haTocTitle a)
              <> inl is
          BulletList items -> concatMap (concatMap blockErrors . itemBlocks) items
          OrderedList items -> concatMap (concatMap blockErrors . itemBlocks) items
          DefList gs -> concatMap (\(DefGroup ts ds) -> concatMap inl ts <> concatMap (concatMap blockErrors) ds) gs
          {- a cell holds a mark of a join alone, or inlines checked as those
          at the top of a paragraph, its line breaks included (root ADR 0636) -}
          TableBlock t -> at (tableErrors t) <> maybe [] inl (tableCaption t) <> concatMap cell (tableHeader t) <> concatMap (concatMap cell) (tableRows t)
          -- the caption, the callouts and the diff marks (golem-driver ADR 0023)
          CodeBlock c ->
            maybe [] inl (codeCaption c)
              -- the span of each line, as any other span (docs/adr/0218)
              <> concat [map (lsp,) (spanErrors fileSize lsp) | Just lsp <- map clSpan (codeLines c)]
              <> at ["注釈の印の番号は 1 から 50 までです" | any (any (\n -> n < 1 || n > 50) . clCallouts) (codeLines c)]
              <> at ["差分のコードの行には差分の印が、ほかのコードの行には印がありません" | any (\l -> isJust (clDiff l) /= codeDiff c) (codeLines c)]
              -- only a code block with a caption has a number to go without (docs/adr/0200; G02134)
              <> at ["キャプションのないコードブロックは番号を持たないので、@nonumber は要りません" | codeNoNumber c, isNothing (codeCaption c)]
          -- a caption holds paragraphs only (docs/adr/0144)
          FigureBlock f -> at (figureSourceErrors fileSize f) <> at (captionErrors f) <> displayedIn (figCaption f) <> concatMap blockErrors [b | b@(Block _ _ _ (Paragraph _ _)) <- figCaption f]
          ChannelOutput _ -> []
          ForcedBreak _ -> []
          PageControl _ -> []
          BlankLines _ -> []
          Separator _ -> []
          TocBlock _ _ -> []
          {- a frame holds paragraphs, or one figure without a caption and the
          arguments that place it (root ADR 0438, root ADR 0527), and is named as
          a style is -}
          FrameBlock name bs ->
            at ["フレームの名前は英小文字で始まり、英小文字、数字、- だけからなります: " <> name | not (frameName name)]
              <> at ["フレームの中身は段落の列か、図版一つです" | not (all isParagraph bs || length [() | Block _ _ _ (FigureBlock _) <- bs] == 1 && length bs == 1)]
              <> at ["フレームの中の図版はキャプションと配置の引数を持てません" | Block _ _ _ (FigureBlock f) <- bs, placed f]
              <> displayedIn bs
              <> concatMap blockErrors bs
          -- the number of a path is a row of the table of the shapes of its file, from 1 (root ADR 0525)
          PathBlock (PathNumber n) -> at ["パスの番号は 1 以上です: " <> T.pack (show n) | n < 1]
          PathBlock (PathDeclared _) -> []
          PathBlock (PathPainted _ _) -> []
          -- a master page is named as a style is (root ADR 0530)
          HideBlock w h -> at (hideSizeErrors h <> foldMap hideSizeErrors w)
          HidePage page x y w h -> at ["黒塗りのページ位置が範囲外です" | page < 1 || x < 0 || y < 0 || w <= 0 || h <= 0]
          -- the lines of a picture drawn with characters, and its least scale (root ADR 0602)
          TextArtBlock (TextArt ls f _ q) ->
            at $
              ["文字で描いた絵の行に改行があります" | any (T.any (`elem` ['\n', '\r'])) ls]
                <> ["文字で描いた絵のフォントの役割の名前が空です" | Just r <- [f], T.null (T.strip r)]
                <> rationalErrors q
                <> ["文字で描いた絵の min-scale は 0 より大きく 1 以下です" | q <= 0 || q > 1]
          -- a quote holds paragraphs only (root ADR 0696)
          QuoteBlock bs ->
            at ["引用の中身は段落の列です" | not (all isParagraph bs)]
              <> concatMap blockErrors bs
          MasterBlock name -> at ["マスターページの名前は英小文字で始まり、英小文字、数字、- だけからなります: " <> name | not (frameName name)]
          MathBlock m -> at (mathErrors m)
          -- only the assembly makes a paragraph that goes on with a theorem (root ADR 0783)
          TheoremBlock st hd is ->
            at (styleRefErrors (Just st) <> ["頭書きのない定理の段落は文書の組み立てだけが作ります" | isNothing (thTitle hd)])
              <> paragraphInlines is
        {- the inlines at the top of a paragraph, where a displayed formula
        stands; the line breaks are between the inlines of the text before,
        between and after the formulas (root ADR 0783) -}
        paragraphInlines is =
          concatMap
            ( \case
                DisplayMath s _ m -> map (s,) (spanErrors fileSize s <> mathErrors m)
                i -> inlineErrors fileSize allowed i
            )
            is
            <> at (nub (concat [breakErrors True xs | TextPart xs <- paragraphParts is]))
        mathErrors m =
          ["ディスプレイ数式の行が空です" | null (mathBlockRows m)]
            <> concatMap (\r -> spanErrors fileSize (mathRowSpan r) <> ["ディスプレイ数式の列が空です" | null (mathRowCells r)]) (mathBlockRows m)
        -- the paragraphs of a caption and of a frame hold no displayed formula, as they hold no block of one (root ADR 0783)
        displayedIn bs = [(s, displayMathMessage) | Block _ _ _ (Paragraph _ is) <- bs, DisplayMath s _ _ <- is]
    frameName name = case T.uncons name of
      Just (c, rest) -> isAsciiLower c && T.all (\x -> isAsciiLower x || isDigit x || x == '-') rest
      Nothing -> False
    isParagraph = \case
      Block _ _ _ (Paragraph _ _) -> True
      _ -> False
    -- a caption, or an argument that places a figure (root ADR 0527)
    placed f = not (null (figCaption f)) || isJust (figWrap f) || isJust (figWidth f) || figRotate f || isJust (figOutline f) || figPlacement f /= noPlacement

{- | The invariants of a table (docs/adr/0262): as many cells in each row
as in the header row, no widths or one for each column, every width but
auto above 0, @nonumber only with a caption, and the built-in table
written as null, as body is for a paragraph.
-}
tableErrors :: Table -> [Text]
tableErrors t =
  ["表のセルの数が一致しません" | any ((/= length h) . length) (tableRows t)]
    <> ["表の列の幅の数が列の数と違います" | not (null ws), length ws /= length h]
    <> ["表の列の幅は 0 より大きい値です" | any nonPositive ws]
    <> ["キャプションのない表は番号を持たないので、@nonumber は要りません" | tableNoNumber t, isNothing (tableCaption t)]
    <> ["表の段落スタイル table は null で表します" | tableStyle t == Just "table"]
    <> styleRefErrors (tableStyle t)
    -- the regions of the joins are rectangles (root ADR 0636)
    <> [joinRegionMessage | Left _ <- [tableSpans h (tableRows t)]]
  where
    h = tableHeader t
    ws = tableWidths t
    nonPositive = \case
      ColumnAuto -> False
      ColumnZw q -> q <= 0
      ColumnAbs x -> x <= 0
      ColumnPercent q -> q <= 0

-- | A mark of a join anywhere but as the only inline of a table cell (root ADR 0636).
joinMarkMessage :: Text
joinMarkMessage = "結合の印は表のセルのただ一つの中身にだけ置けます"

-- | A displayed formula anywhere but at the top of a paragraph of the flow (root ADR 0783).
displayMathMessage :: Text
displayMathMessage = "ディスプレイの数式は段落の直下にだけ置けます"

{- | Joins that do not make rectangles (root ADR 0636): a region that is
not a rectangle, a join to the left in the first column, a join up in the
header row or the first body row.
-}
joinRegionMessage :: Text
joinRegionMessage = "表の結合の領域が長方形ではありません"

figureSourceErrors :: (FileId -> Maybe Int) -> Figure -> [Text]
figureSourceErrors fileSize f = case figSource f of
  FigureFile _ -> []
  FigureTikz body opts -> tikzSourceErrors fileSize body opts

tikzSourceErrors :: (FileId -> Maybe Int) -> [LocatedText] -> Maybe LocatedText -> [Text]
tikzSourceErrors fileSize body opts = concatMap (spanErrors fileSize . locSpan) (body <> maybe [] pure opts)

{- | A caption of a figure holds paragraphs only (docs/adr/0144): the
outputs set nothing else of it, so anything else would vanish.
-}
captionErrors :: Figure -> [Text]
captionErrors f = ["図版のキャプションには段落だけを置けます" | not (all (isParagraph . blockBody) (figCaption f))]
  where
    isParagraph = \case
      Paragraph _ _ -> True
      _ -> False

{- | A line break stands only between two inlines at the top of a
paragraph, never two in a row (docs/adr ADR 0005).
-}
breakErrors :: Bool -> [InlineF r] -> [Text]
breakErrors top is =
  ["改行は段落の最上位のインラインの間にだけ置けます" | any nested is || topLevel]
  where
    isBreak = \case
      LineBreak _ -> True
      _ -> False
    topLevel
      | not top = any isBreak is
      | otherwise = case is of
          [] -> False
          (x : _) -> isBreak x || isBreak (last is) || or (zipWith (\a b -> isBreak a && isBreak b) is (drop 1 is))
    nested :: InlineF r -> Bool
    nested = \case
      Ruby _ _ a -> any (\x -> isBreak x || nested x) (raBase a)
      Kenten _ _ xs -> deep xs
      Color _ _ xs -> deep xs
      CharStyle _ _ xs -> deep xs
      OpenTypeFeatures _ _ _ xs -> deep xs
      FontAxes _ _ _ xs -> deep xs
      FontFallback _ _ xs -> deep xs
      Outlined _ xs -> deep xs
      Note _ _ _ bs -> deep (concat (noteParagraphs bs))
      Sidenote _ _ _ bs -> deep (concat (noteParagraphs bs))
      Endnote _ _ _ bs -> deep (concat (noteParagraphs bs))
      Cite _ items -> deep (citeInlines items)
      Link _ _ xs -> deep xs
      Lang _ _ xs -> deep xs
      Resolved _ _ _ xs -> deep xs
      Distribute _ _ xs -> deep xs
      Boxed _ _ xs -> deep xs
      _ -> False
    deep :: [InlineF r] -> Bool
    deep = any (\x -> isBreak x || nested x)

-- Inline ruby options are also checked on the plugin boundary (root ADR 0379).
rubyErrors :: RubyAnnotation -> [Text]
rubyErrors a =
  let opts = raOptions a
      positive = case roSize opts of Nothing -> True; Just (RubySizeAbsolute n) -> n > 0; Just (RubySizeRelative r) -> r > 0
      representable = case roSize opts of Nothing -> True; Just (RubySizeAbsolute (Sp n)) -> inInt64 n; Just (RubySizeRelative r) -> inInt64 (numerator r) && inInt64 (denominator r)
      validMarks reading marks = (null marks || length marks == maybe 0 T.length reading) && all (maybe True (`elem` ["sesame", "open-sesame", "dot", "open-dot", "circle", "open-circle", "double-circle", "open-double-circle", "triangle", "open-triangle"])) marks
   in ["ルビの読みのサイズは正でなければなりません" | not positive]
        <> ["ルビの寸法が意味論 IR の範囲外です" | not representable]
        <> ["ルビの配置が不正です" | maybe False (`notElem` ["start", "center", "1-2-1", "0-1-0"]) (roAlign opts)]
        -- a reading on the other side and the reading beside it are not empty (root ADR 0511)
        <> ["両側ルビの読みは空にできません" | Just other <- [raOtherReading a], T.null (raReading a) || T.null other]
        <> ["ルビの圏点が不正です" | not (validMarks (Just (raReading a)) (roReadingKenten opts) && validMarks (raOtherReading a) (roOtherKenten opts))]

spanErrors :: (FileId -> Maybe Int) -> SrcSpan -> [Text]
spanErrors fileSize (SrcSpan f s e) = case fileSize f of
  Nothing -> ["存在しないファイルの位置です"]
  Just n -> ["ソース位置がファイルの範囲外です" | s < 0 || e < s || e > n]

inlineErrors :: (FileId -> Maybe Int) -> [DeferredExpr] -> InlineF r -> [(SrcSpan, Text)]
inlineErrors fileSize allowed i =
  own (spanErrors fileSize (inlineSpan i)) <> case i of
    Tcy _ (TcyNumber q) -> own (rationalErrors q)
    Number _ q st -> own (rationalErrors q <> ["明示した縦中横は TcyNumber で表します" | st == Just StyleTcy])
    Ruby _ _ a -> own (rubyErrors a) <> concatMap (inlineErrors fileSize allowed) (raBase a)
    Kenten _ _ xs -> sub xs
    Color _ _ xs -> sub xs
    CharStyle _ _ xs -> sub xs
    VariationGlyph _ base selector fallback ->
      own $
        fallbackErrors fallback
          <> ["異体字セレクタの並びが不正です" | isSpace base || (base >= '\xD800' && base <= '\xDFFF') || isSelector base || not (isSelector selector)]
    DirectCid _ (numberSpan, number) (roleSpan, role) (collectionSpan, collection) fallback ->
      concat [map (x,) (spanErrors fileSize x) | x <- [numberSpan, roleSpan, collectionSpan]]
        <> own ["CID は 1 から 65535 の範囲です" | number < 1 || number > 65535]
        <> own ["CID のフォントの役割名が空です" | T.null (T.strip role)]
        <> own ["CID の文字集合が不正です" | not (validCollection collection)]
        <> own ["CID の本文は書記素クラスタ一つです" | length (graphemeClusters fallback) /= 1 || T.all isSpace fallback]
    OpenTypeFeatures _ features fallback xs ->
      sub xs
        <> own (fallbackErrors fallback)
        <> concat [map (at,) (spanErrors fileSize at <> ["OpenType の機能が不正です" | isNothing (parseFeature feature)]) | (at, feature) <- features]
        <> own ["OpenType の機能と本文が必要です" | null features || null xs]
    FontAxes _ instanceName axes xs ->
      sub xs
        <> concat [map (at,) (spanErrors fileSize at <> ["インスタンス名が空です" | T.null (T.strip name)]) | (at, name) <- maybe [] pure instanceName]
        <> concat [map (at,) (spanErrors fileSize at <> rationalErrors val <> ["軸のタグが不正です" | not (isFeatureTag tag)]) | (at, tag, val) <- axes]
        <> own ["インスタンス名または軸の指定と本文が必要です" | null xs || isNothing instanceName && null axes]
        <> own ["軸のタグが重複しています" | let tags = [t | (_, t, _) <- axes], length tags /= length (nub tags)]
    Outlined _ xs -> sub xs
    -- one unit of text with no line break, and a role named when one is given (root ADR 0602)
    InlineUnit _ a t ->
      own $
        ["一塊のインラインの本文が空です" | T.null t]
          <> ["一塊のインラインの本文に改行があります" | T.any (`elem` ['\n', '\r']) t]
          <> ["一塊のインラインのフォントの役割の名前が空です" | Just f <- [unitFont a], T.null (T.strip f)]
    FontFallback _ roles xs ->
      sub xs
        <> concat [map (at,) (spanErrors fileSize at <> ["代替先の出力または役割の指定が不正です" | t `notElem` ["pdf", "html", "epub"] || T.null role]) | (t, at, role) <- roles]
        <> own ["代替先と本文が必要です" | null roles || null xs]
    Deferred _ e -> own ["プラグインが新しい遅延式を作っています" | e `notElem` allowed]
    Note _ _ _ bs -> noteErrors ["脚注の本文は一つ以上の段落です" | null bs] bs
    Sidenote _ _ _ bs -> noteErrors ["傍注の本文は段落をちょうど一つ持ちます" | length bs /= 1] bs
    -- an endnote, as a footnote (root ADR 0412)
    Endnote _ _ _ bs -> noteErrors ["章末の注の本文は一つ以上の段落です" | null bs] bs
    Cite _ is -> own (citeErrors is) <> sub (citeInlines is)
    IndexMark _ (IndexEntry ts rs k) ->
      own
        ( ["索引の項目の段の数が不正です" | null ts || length ts > 2 || length ts /= length rs]
            -- a term is set in the index, away from its mark (root ADR 0789)
            <> ["索引の語には、注、索引の印、引用、相互参照、改行を書けません" | any (any placedInline) ts]
            -- a target of one level or two, none empty (docs/adr/0265)
            <> case k of
              IndexSee _ target -> ["索引の参照先の段の数が不正です" | null target || length target > 2 || any T.null target]
              _ -> []
        )
        <> concatMap sub ts
    -- negative amounts are not written (docs/adr ADR 0019)
    Aki _ a -> own ["アキの量が負です" | negativeAki a]
    HideInline _ w -> own (hideSizeErrors w)
    Kern _ q -> own (rationalErrors q)
    -- a width greater than 0 (root ADR 0491)
    Distribute _ w xs -> own ["distribute の幅が 0 以下です" | not (positiveAki w)] <> sub xs
    -- a width greater than 0 and the tracking inside of a character style (root ADR 0661)
    Boxed _ b xs ->
      own
        ( rationalErrors (ibWidth b)
            <> ["箱の幅が 0 以下です" | ibWidth b <= 0]
            <> ["箱の内側の字送りが -1000 から 10000 までにありません" | Just n <- [ibInnerTracking b], n < -1000 || n > 10000]
        )
        <> sub xs
    -- the body sends nothing to another channel (golem-doc ADR 0007)
    ChannelItem _ c ->
      sub (ciBody c)
        <> own (breakErrors False (ciBody c))
        <> own ["チャネルの項目の本文に置けない要素があります" | any sends (ciBody c)]
    -- a URL that passes the checks, and no element inside that is a link itself (docs/adr ADR 0182)
    Link _ u xs -> own (linkOwnErrors u xs) <> sub xs
    -- a tag of the form of BCP 47 (docs/adr ADR 0187)
    Lang _ l xs -> own (langTagErrors (Just l)) <> sub xs
    -- only the assembly resolves a reference, after the plugins (docs/adr/0215, 0229)
    Resolved {} -> own ["解決した参照は文書の組み立てだけが作ります"]
    -- one grapheme that is not empty (root ADR 0631)
    QuoteMark _ _ t -> own ["[q] の引用符は書記素一つです" | length (graphemeClusters t) /= 1]
    -- a mark of a join that is the only inline of a cell is not checked as an inline (root ADR 0636)
    JoinLeft _ -> own [joinMarkMessage]
    JoinUp _ -> own [joinMarkMessage]
    -- one at the top of a paragraph is not checked as an inline (root ADR 0783)
    DisplayMath {} -> own [displayMathMessage]
    TikzInline _ _ body opts -> own (tikzSourceErrors fileSize body opts)
    _ -> []
  where
    isSelector c = c >= '\xFE00' && c <= '\xFE0F' || c >= '\xE0100' && c <= '\xE01EF'
    validCollection collection = case T.splitOn "-" collection of
      [registry, ordering] -> not (T.null registry || T.null ordering || T.any isSpace collection)
      _ -> False
    own = map (inlineSpan i,)
    sub :: [InlineF q] -> [(SrcSpan, Text)]
    sub = concatMap (inlineErrors fileSize allowed)
    fallbackErrors fallback = ["代替文字は空でない文字列でなければなりません" | maybe False (T.null . T.strip) fallback]
    {- the body of a footnote: one paragraph or more, of a sidenote: one
    paragraph; paragraphs without a paragraph style, their inlines checked
    as those of a note were (docs/adr/0263) -}
    noteErrors counted bs =
      own counted
        <> own ["注の本文には段落スタイルのない段落だけを置けます" | not (all plain bs)]
        <> concat [map (bsp,) (spanErrors fileSize bsp <> langTagErrors blang) | Block bsp _ blang _ <- bs]
        <> concatMap sub (noteParagraphs bs)
    plain = \case
      Block _ _ _ (Paragraph Nothing _) -> True
      _ -> False
    {- a citation of one item or more, their keys distinct, with values
    that the outputs can set (docs/adr/0266) -}
    citeErrors is =
      ["引用は一つ以上の文献を持ちます" | null is]
        <> ["引用に同じキーが二度あります: " <> k | k <- twice (map citKey is)]
        <> concat [locatorErrors l | Just l <- map citLocator is]
        -- an affix is set in the mark, as a term in the index (root ADR 0790)
        <> ["引用の前置きと後置きには、注、索引の印、引用、相互参照、改行を書けません" | any placedInline (citeInlines is)]
    locatorErrors (Locator _ v) = case v of
      LocNumber n -> ["引用の位置の数が負です" | n < 0]
      LocRange a b -> ["引用の位置の範囲が負か逆向きです" | a < 0 || b < a]
      LocText t -> ["引用の位置の文字列が空です" | T.null t]
    twice ks = nub [k | (n, k) <- zip [0 :: Int ..] ks, k `elem` take n ks]
    sends :: InlineF q -> Bool
    sends = \case
      Note {} -> True
      Sidenote {} -> True
      Endnote {} -> True
      IndexMark {} -> True
      Cite {} -> True
      ChannelItem {} -> True
      Ruby _ _ a -> any sends (raBase a)
      Kenten _ _ xs -> any sends xs
      Color _ _ xs -> any sends xs
      CharStyle _ _ xs -> any sends xs
      OpenTypeFeatures _ _ _ xs -> any sends xs
      FontAxes _ _ _ xs -> any sends xs
      FontFallback _ _ xs -> any sends xs
      Outlined _ xs -> any sends xs
      Link _ _ xs -> any sends xs
      Lang _ _ xs -> any sends xs
      Resolved _ _ _ xs -> any sends xs
      Distribute _ _ xs -> any sends xs
      Boxed _ _ xs -> any sends xs
      _ -> False
    negativeAki = \case
      AkiZw r -> r < 0
      AkiAbs x -> x < 0
    positiveAki = \case
      AkiZw r -> r > 0
      AkiAbs x -> x > 0

-- | The errors of a link itself: its URL, and the elements inside it that are links (docs/adr ADR 0182).
linkOwnErrors :: Text -> [InlineF r] -> [Text]
linkOwnErrors u xs =
  [urlProblemMessage p u | Just p <- [checkUrl u]]
    <> ["リンクの中にリンクになる要素は置けません: " <> e | e <- linkElements xs]

{- | The errors of the links among inlines at any depth (docs/adr ADR
0182), for the inlines a command of a plugin puts out.
-}
linkErrors :: [InlineF r] -> [Text]
linkErrors = concatMap $ \case
  Link _ u xs -> linkOwnErrors u xs <> linkErrors xs
  Ruby _ _ a -> linkErrors (raBase a)
  Kenten _ _ xs -> linkErrors xs
  Color _ _ xs -> linkErrors xs
  CharStyle _ _ xs -> linkErrors xs
  OpenTypeFeatures _ _ _ xs -> linkErrors xs
  FontAxes _ _ _ xs -> linkErrors xs
  FontFallback _ _ xs -> linkErrors xs
  Outlined _ xs -> linkErrors xs
  Note _ _ _ bs -> concatMap linkErrors (noteParagraphs bs)
  Sidenote _ _ _ bs -> concatMap linkErrors (noteParagraphs bs)
  Endnote _ _ _ bs -> concatMap linkErrors (noteParagraphs bs)
  Cite _ is -> linkErrors (citeInlines is)
  IndexMark _ e -> concatMap linkErrors (ieTerms e)
  ChannelItem _ c -> linkErrors (ciBody c)
  Lang _ _ xs -> linkErrors xs
  Resolved _ _ _ xs -> linkErrors xs
  Distribute _ _ xs -> linkErrors xs
  Boxed _ _ xs -> linkErrors xs
  _ -> []

-- | The message of a language tag not of the form of BCP 47 (G02132, docs/adr ADR 0187).
langTagMessage :: Text -> Text
langTagMessage l = "言語のタグの形が誤っています: " <> l

-- | The error of the language tag of a block or a language span, if it is not of the form (docs/adr ADR 0187).
langTagErrors :: Maybe Text -> [Text]
langTagErrors = \case
  Just l | not (isLanguageTag l) -> [langTagMessage l]
  _ -> []

{- | The errors of the language spans among inlines at any depth (docs/adr
ADR 0187), for the inlines a command of a plugin puts out.
-}
langErrors :: [InlineF r] -> [Text]
langErrors = concatMap $ \case
  Lang _ l xs -> langTagErrors (Just l) <> langErrors xs
  Link _ _ xs -> langErrors xs
  Ruby _ _ a -> langErrors (raBase a)
  Kenten _ _ xs -> langErrors xs
  Color _ _ xs -> langErrors xs
  CharStyle _ _ xs -> langErrors xs
  OpenTypeFeatures _ _ _ xs -> langErrors xs
  FontAxes _ _ _ xs -> langErrors xs
  FontFallback _ _ xs -> langErrors xs
  Outlined _ xs -> langErrors xs
  Note _ _ _ bs -> concat [langTagErrors l | Block _ _ l _ <- bs] <> concatMap langErrors (noteParagraphs bs)
  Sidenote _ _ _ bs -> concat [langTagErrors l | Block _ _ l _ <- bs] <> concatMap langErrors (noteParagraphs bs)
  Endnote _ _ _ bs -> concat [langTagErrors l | Block _ _ l _ <- bs] <> concatMap langErrors (noteParagraphs bs)
  Cite _ is -> langErrors (citeInlines is)
  IndexMark _ e -> concatMap langErrors (ieTerms e)
  ChannelItem _ c -> langErrors (ciBody c)
  Resolved _ _ _ xs -> langErrors xs
  Distribute _ _ xs -> langErrors xs
  Boxed _ _ xs -> langErrors xs
  _ -> []

inlineSpan :: InlineF r -> SrcSpan
inlineSpan = \case
  Text s _ -> s
  Ruby s _ _ -> s
  Kenten s _ _ -> s
  Color s _ _ -> s
  CharStyle s _ _ -> s
  OpenTypeFeatures s _ _ _ -> s
  FontAxes s _ _ _ -> s
  FontFallback s _ _ -> s
  Outlined s _ -> s
  InlineUnit s _ _ -> s
  VariationGlyph s _ _ _ -> s
  DirectCid s _ _ _ _ -> s
  Tcy s _ -> s
  Warichu s _ -> s
  Upright s _ -> s
  Number s _ _ -> s
  Ref s _ _ -> s
  Deferred s _ -> s
  Note s _ _ _ -> s
  Sidenote s _ _ _ -> s
  Endnote s _ _ _ -> s
  IndexMark s _ -> s
  Cite s _ -> s
  ProofComment s _ -> s
  LineBreak s -> s
  Aki s _ -> s
  Kern s _ -> s
  Fill s -> s
  HideInline s _ -> s
  Distribute s _ _ -> s
  Boxed s _ _ -> s
  MathInline s _ _ -> s
  DisplayMath s _ _ -> s
  TikzInline s _ _ _ -> s
  ChannelItem s _ -> s
  Link s _ _ -> s
  Lang s _ _ -> s
  Resolved s _ _ _ -> s
  QuoteMark s _ _ -> s
  JoinLeft s -> s
  JoinUp s -> s

rationalErrors :: Rational -> [Text]
rationalErrors q = ["数が意味論 IR の有理数の範囲外です" | not (inInt64 (numerator q) && inInt64 (denominator q)) || denominator q < 1 || gcd (numerator q) (denominator q) /= 1]

hideSizeErrors :: AkiAmount -> [Text]
hideSizeErrors (AkiZw n) = rationalErrors n <> ["黒塗りの寸法は正の値です" | n <= 0]
hideSizeErrors (AkiAbs n) = ["黒塗りの寸法は正の値です" | n <= 0]

-- | The keys of a paragraph style (root ADR 0467): based-on is the name, never a key.
styleRefErrors :: Maybe StyleRef -> [Text]
styleRefErrors st = ["段落スタイルのキーに based-on は書けません" | Just r <- [st], Map.member "based-on" (styleRefKeys r)]
