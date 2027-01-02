{- | TikZ compilation, math-node measurement, PDF mark conversion, and SVG
generation (root ADR 0642, 0690, 0692, 0701).
-}
module Golem.Typeset.Tikz
  ( tikzSource,
    isTikzSource,
    tikzColorOf,
    tikzEnv,
    tikzBook,
    tikzWebBook,
    mathGlyphs,
    tikzFigureLabelTexts,
    tikzFigureMarks,
    tikzFigureSvg,
    tikzOverfulls,
  )
where

import Control.Monad (zipWithM)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Either (partitionEithers)
import Data.Foldable (toList)
import Data.List (mapAccumL, nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, listToMaybe, mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble (Book (..), LinePicture (..), bookTexts)
import Golem.Color qualified as Color
import Golem.Doc.Drawing qualified as D
import Golem.Doc.IR
import Golem.Doc.Made (documentPictures, pictureKey)
import Golem.Font (GlyphOutline (..), OutlineSegment (..))
import Golem.Layout.KnuthPlass (MathBox (..))
import Golem.Layout.Look (Look (..))
import Golem.LayoutSpec (PageGeometry (..), pageGeometry)
import Golem.Length (Sp (..), Unit (Pt), fromSp, zwToSp)
import Golem.Length.Decimal (showRationalDigits)
import Golem.Math.Layout qualified as ML
import Golem.Math.Syntax (Macro, MathDiag (..), mathDiagnostic, mathExprToTex, nodesToMathExpr, parseMathWithDiags, parseStyleMacros)
import Golem.Pdf qualified as P
import Golem.Pdf.Rect (Rect (..))
import Golem.Project.Style.Types (Style (..), Swatch (..))
import Golem.Syntax (Diagnostic (..), FileId (..), Severity (Error), SrcSpan (..), diagnostic, mkSpan)
import Golem.Tikz
import Golem.Tikz.IR
import Golem.Typeset.Fonts (FontProvider, LoadedFonts (..), PdfInput (..), Shaped (..), bodyRole, docStyle, loadPdfFonts)
import Golem.Typeset.Label (LabelPiece (..), Placed (..), PlacedPart (..), SetPiece (..), placePart, setPiece)
import Golem.Typeset.Math (inlineMathBoxOf, mathFontOf)
import Golem.Typeset.RuleShape (printInks)
import Golem.Typeset.TikzText

tikzPrefix :: Text
tikzPrefix = "golem-tikz:"

tikzSource :: Int -> Text
tikzSource n = tikzPrefix <> T.pack (show n)

isTikzSource :: Text -> Bool
isTikzSource = T.isPrefixOf tikzPrefix

{- | The colour of a swatch: for the PDF for print with its plates and its
overprint (root ADR 0837), for the others its process colour.
-}
tikzColorOf :: Bool -> Style -> Text -> Maybe TikzColor
tikzColorOf printed style name = do
  Swatch (c, m, y, k) <- Map.lookup name (stSwatches style)
  pure (TikzColor (CmykColor (c * 100) (m * 100) (y * 100) (k * 100)) (if printed then printInks style name else Nothing))

-- | The compilation of the pictures of a file, whose character styles and hyphenation their type has (root ADR 0805).
tikzEnv :: Bool -> PdfInput -> PageGeometry -> LoadedFonts -> FileId -> TikzEnv
tikzEnv printed inp geom fonts fid =
  TikzEnv
    { teColor = tikzColorOf printed style,
      teStyleColor = \names -> lkColor (typeLook style size names) >>= tikzColorOf printed style,
      teNode = measureNode fonts style size,
      teLines = textLines inp geom fonts fid,
      teFile = fid,
      teFontSize = realToFrac (fromSp Pt size),
      teStyles = stTikzStyles style
    }
  where
    style = docStyle inp fid
    size = pgFontSize geom

measureNode :: LoadedFonts -> Style -> Sp -> [LabelRun] -> NodeBox
measureNode fonts style size runs =
  let boxes = map measureRun runs
      w = sum (map nbWidth boxes)
      h = maximum (0 : map nbHeight boxes)
      d = maximum (0 : map nbDepth boxes)
      top = maximum (0 : map nbTop boxes)
   in NodeBox w h d top
  where
    pt = realToFrac (fromSp Pt size) :: Double
    measureRun run
      | styledRun run = styled run
      | otherwise =
          let NodeBox w h d top = measurePart (lrPart run)
              scale = lrScale run
           in NodeBox (scale * w) (scale * h) (scale * d) (scale * top)
    textBox width em = NodeBox width (0.75 * em) (0.25 * em) (0.88 * em)
    emptyBox = NodeBox 0 0 0 0
    -- in a character style, as the body sets it (root ADR 0805)
    styled run = case lrPart run of
      Literal t
        | not (T.null t) ->
            let look = typeLook style (Sp (round (toRational (unSp size) * toRational (lrScale run)))) (lrStyle run)
                em = realToFrac (fromSp Pt (lkSize look))
             in textBox (realToFrac (fromSp Pt (fst (typeGlyphs fonts look t)))) em
      _ -> emptyBox
    measurePart = \case
      Literal "" -> emptyBox
      part -> case labelPiece fonts style part of
        SetText gs -> textBox (sum (map (realToFrac . shAdvance) gs) * pt) pt
        SetMath _ box ->
          let h = realToFrac (ML.bH box) * pt
           in NodeBox (realToFrac (ML.bW box) * pt) h (realToFrac (ML.bD box) * pt) h

{- | A part of the label of a node in the role of the body, a formula with
the macros of style.toml; without a font for math it is its source. A piece
of a formula is made only with that font (root ADR 0805).
-}
labelPiece :: LoadedFonts -> Style -> LabelPart -> SetPiece
labelPiece fonts style = \case
  Literal t -> text t
  Formula tex -> fromMaybe (text tex) (setPiece fonts role (MathPiece (formula tex)))
  FormulaPiece k tex -> maybe (SetText []) (\mf -> SetMath (ML.mfFace mf) (inlineMathBoxOf mf (MathBoxPiece k (formula tex)))) (mathFontOf fonts role)
  where
    role = bodyRole style
    text = fromMaybe (SetText []) . setPiece fonts role . TextPiece
    formula tex = nodesToMathExpr (fst (parseMathWithDiags (fst (parseStyleMacros (stMathMacros style))) tex))

{- | The glyphs of a formula with their characters: a glyph of the font of
the formula has a space, and the glyph 0 of a character of \text that the
font does not have has that character.
-}
mathGlyphs :: ML.Box -> [(Rational, Rational, Rational, Int, Int, Text)]
mathGlyphs box = mapMaybe glyph (ML.bItems box)
  where
    glyph = \case
      ML.IGlyph x y s face g -> Just (x, y, s, face, g, " ")
      ML.INotdef x y s face t -> Just (x, y, s, face, 0, t)
      _ -> Nothing

{- | The labels in the order their items were written. A broken formula has
several consecutive pieces carrying the same source and is read once.
-}
tikzFigureLabelTexts :: (FileId -> Style) -> TikzFigure -> [Text]
tikzFigureLabelTexts styleOf tf =
  [ T.concat (map (textOf . lrPart) (tlContent label))
  | LabelItem label <- tfItems tf
  ]
  where
    macros = fst (parseStyleMacros (stMathMacros (styleOf (tfFile tf))))
    expanded source = mathExprToTex (nodesToMathExpr (fst (parseMathWithDiags macros source)))
    textOf = \case
      Literal t -> t
      Formula t -> expanded t
      FormulaPiece 0 t -> expanded t
      FormulaPiece _ _ -> ""

{- | Compile all FigureTikz in a Book, replacing them with FigureFile
"golem-tikz:N", and the pictures in the lines (root ADR 0786), whose
drawings are by their names and whose sizes the book takes. For print the
colours are on their plates (root ADR 0837).
-}
tikzBook :: Bool -> PdfInput -> PageGeometry -> LoadedFonts -> Book -> Either [Diagnostic] (Book, Map Text TikzFigure)
tikzBook printed inp geom fonts book =
  case concat errors <> lineErrors of
    [] -> Right (book {bookDocs = docs, bookLinePictures = Map.map (linePicture size) lines'}, Map.union lines' (Map.fromList (concat figs)))
    ds -> Left ds
  where
    style = piStyle inp
    size = pgFontSize geom
    macros = fst (parseStyleMacros (stMathMacros style))
    (lines', lineErrors) = foldl' line (Map.empty, []) [(tikzEnv printed inp geom fonts fid, picture) | d@(Document fid _) <- bookTexts book, picture <- documentPictures d]
    line (done, es) (env, (body, opts))
      | Map.member key done = (done, es)
      | otherwise = case compileInlineTikz env opts body of
          Left tds -> (done, es <> map tikzDiagnostic tds)
          Right tf -> (Map.insert key tf done, es <> formulaErrors macros body tf)
      where
        key = pictureKey body opts
    tikzDiagnostic d = (diagnostic (tdCode d) Error (tdSpan d) (tdMessage d)) {diagRelated = tdRelated d}
    (docs, figs, errors) = unzip3 (snd (mapAccumL doc 1 (bookDocs book)))
    doc k (Document fid bs) = let (k', (bs', fs, es)) = blocks (tikzEnv printed inp geom fonts fid) k bs in (k', (Document fid bs', fs, es))
    blocks env k bs =
      let (k', rs) = mapAccumL (block env) k bs
       in (k', ([b | (b, _, _) <- rs], concat [f | (_, f, _) <- rs], concat [e | (_, _, e) <- rs]))
    block env k b@(Block sp lbl lang body) = case body of
      FigureBlock fig@Figure {figSource = FigureTikz bodyLines mOpts} ->
        case compileTikz env mOpts bodyLines of
          Left tds ->
            let ds = map tikzDiagnostic tds
             in (k, (b, [], ds))
          Right tf ->
            let src = tikzSource k
             in (k + 1, (Block sp lbl lang (FigureBlock fig {figSource = FigureFile src}), [(src, tf)], formulaErrors macros bodyLines tf))
      BulletList items -> let (k', (is, f, e)) = listItems env k items in (k', (Block sp lbl lang (BulletList is), f, e))
      OrderedList items -> let (k', (is, f, e)) = listItems env k items in (k', (Block sp lbl lang (OrderedList is), f, e))
      DefList gs ->
        let (k', rs) = mapAccumL (\j g -> mapAccumL (blocks env) j (dgDefs g)) k gs
         in (k', (Block sp lbl lang (DefList [g {dgDefs = [x | (x, _, _) <- r]} | (g, r) <- zip gs rs]), concat [f | r <- rs, (_, f, _) <- r], concat [e | r <- rs, (_, _, e) <- r]))
      FrameBlock name held ->
        let (k', (bs', f, e)) = blocks env k held
         in (k', (Block sp lbl lang (FrameBlock name bs'), f, e))
      QuoteBlock held ->
        let (k', (bs', f, e)) = blocks env k held
         in (k', (Block sp lbl lang (QuoteBlock bs'), f, e))
      TocBlock d held ->
        let (k', (bs', f, e)) = blocks env k (toList held)
         in (k', (Block sp lbl lang (TocBlock d (overTocBody (const bs') held)), f, e))
      _ -> (k, (b, [], []))
    listItems env k items =
      let (k', rs) = mapAccumL (\j i -> blocks env j (itemBlocks i)) k items
       in (k', ([i {itemBlocks = x} | (i, (x, _, _)) <- zip items rs], concat [f | (_, f, _) <- rs], concat [e | (_, _, e) <- rs]))

{- | The errors of the formulas in the nodes of a picture (root ADR 0639),
once for each formula, where it is in the source of the picture; a formula
that is not there as it is drawn, as one made in a loop, has the first line of
the picture, and the same error of many of them is one.
-}
formulaErrors :: Map Text Macro -> [LocatedText] -> TikzFigure -> [Diagnostic]
formulaErrors macros body tf =
  nub
    [ mathDiagnostic place found
    | tex <- nub (concat [formulaIn (lrPart run) | LabelItem l <- tfItems tf, run <- tlContent l]),
      let (_, diags) = parseMathWithDiags macros tex,
      not (null diags),
      let (place, exact) = placeOf tex,
      found <- if exact then diags else [d {mdSpan = (0, spanEnd place - spanStart place), mdDefSpan = Nothing} | d <- diags]
    ]
  where
    formulaIn = \case
      Formula t -> [t]
      FormulaPiece _ t -> [t]
      Literal _ -> []
    placeOf tex = case [at | l <- body, Just at <- [within tex l]] of
      at : _ -> (at, True)
      [] -> (maybe (mkSpan (FileId 0) 0 0) locSpan (listToMaybe body), False)
    within tex (LocatedText (SrcSpan fid from to) line)
      | T.null rest || to - from /= bytes line = Nothing
      | otherwise = let start = from + bytes before in Just (SrcSpan fid start (start + bytes tex))
      where
        (before, rest) = T.breakOn tex line
    bytes = BS.length . TE.encodeUtf8

{- | The size of a picture in a line, in the size of the type of the body:
whole units of that size, so that what is as tall as the pitch of the
lines is not taller by a rounding.
-}
linePicture :: Sp -> TikzFigure -> LinePicture
linePicture size tf = LinePicture (part width) (part (height - depth)) (part depth) Nothing Nothing
  where
    (width, height, depth) = (sp (tfWidth tf), sp (tfHeight tf), sp (tfBaseline tf))
    sp pt = round (toRational pt * 65536) :: Integer
    part n = fromInteger n / fromIntegral (unSp size)

bookHasTikz :: Book -> Bool
bookHasTikz book = or [any hasTikz (docBlocks d) || not (null (documentPictures d)) | d <- bookTexts book]
  where
    hasTikz (Block _ _ _ body) = case body of
      FigureBlock Figure {figSource = FigureTikz {}} -> True
      BulletList items -> any (any hasTikz . itemBlocks) items
      OrderedList items -> any (any hasTikz . itemBlocks) items
      DefList gs -> any (any (any hasTikz) . dgDefs) gs
      FrameBlock _ held -> any hasTikz held
      QuoteBlock held -> any hasTikz held
      TocBlock _ held -> any hasTikz held
      _ -> False

{- | Compile TikZ figures in a Book to SVG assets for HTML/EPUB (root ADR
0642, 0701), with the characters drawn as glyph 0: where each is, its text
and the file of its font (root ADR 0804).
-}
tikzWebBook :: FontProvider -> PdfInput -> IO (Either [Diagnostic] (Book, [(SrcSpan, Text, FilePath)]))
tikzWebBook provider inp
  | not (bookHasTikz book) = pure (Right (book, []))
  | otherwise = case pageGeometry (piStyleFile inp) False (piStyle inp) of
      Left ds -> pure (Left ds)
      Right geom -> do
        loaded <- loadPdfFonts provider inp
        pure $ do
          fonts <- loaded
          (drawn, tfMap) <- tikzBook False inp geom fonts book
          let existingUsed = Set.fromList (Map.keys (bookImages book))
              (st', results) = mapAccumL (rewriteDoc fonts (pgFontSize geom) tfMap) (existingUsed, Map.empty) (bookDocs drawn)
              (docs', svgsList, foundList) = unzip3 results
              svgs = Map.unions svgsList
              (svgErrs, missing) = partitionEithers (concat foundList)
              (_, lineSvgs) = mapAccumL (lineImage fonts geom) st' [(key, turned, tf) | (key, tf) <- Map.toList tfMap, not (isTikzSource key), turned <- False : [True | pgVertical geom]]
              (lineErrs, lineImages) = partitionEithers lineSvgs
              paths = Map.fromList [((key, turned), path) | (key, turned, path, _) <- lineImages]
              lineMissing = concat [missingOf fonts (pgFontSize geom) (pictureSpan key) tf | (key, tf) <- Map.toList tfMap, not (isTikzSource key)]
              withImage key p = p {lpImage = Map.lookup (key, False) paths, lpTurned = Map.lookup (key, True) paths}
          case svgErrs <> lineErrs of
            d : _ -> Left [d]
            [] ->
              Right
                ( drawn
                    { bookDocs = docs',
                      bookImages = Map.unions [bookImages book, svgs, Map.fromList [(path, bytes) | (_, _, path, bytes) <- lineImages]],
                      bookLinePictures = Map.mapWithKey withImage (bookLinePictures drawn)
                    },
                  missing <> lineMissing
                )
  where
    book = piBook inp
    missingOf fonts fontSize at tf =
      [ (at, t, fst (lfFaceFile fonts (ix `div` 2)))
      | (P.FontRef ix, 0, t, _) <- snd (tikzFigureMarks fonts (docStyle inp) False fontSize (Rect 0 0 (ptToSp (tfWidth tf)) (ptToSp (tfHeight tf))) tf)
      ]
    ptToSp pt = Sp (round (pt * 65536))
    -- a picture in a line, also turned as a whole in a vertical book (root ADR 0786); its words are on its element
    lineImage fonts geom st (key, turned, tf) = case tikzFigureSvg fonts inp (pgFontSize geom) turned "" tf of
      Left why -> (st, Left (diagnostic "G08810" Error (pictureSpan key) why))
      Right bytes -> let (path, _, next) = allocSvgPath st bytes in (next, Right (key, turned, path, bytes))
    pictureSpan key = fromMaybe (mkSpan (piStyleFile inp) 0 0) (listToMaybe [locSpan l | d <- bookTexts book, (body, opts) <- documentPictures d, pictureKey body opts == key, l <- body])
    rewriteDoc fonts fontSize tfMap st (Document fid bs) =
      let (st', (bs', svgs, errs)) = rewriteBlocks fonts fontSize tfMap st bs
       in (st', (Document fid bs', svgs, errs))
    rewriteBlocks fonts fontSize tfMap st = foldl step (st, ([], Map.empty, []))
      where
        step (s, (accB, accM, accE)) b =
          let (s', (b', m', e')) = rewriteBlock fonts fontSize tfMap s b
           in (s', (accB <> [b'], Map.union accM m', accE <> e'))
    rewriteBlock fonts fontSize tfMap st b@(Block sp lbl lang body) = case body of
      FigureBlock fig@Figure {figSource = FigureFile src}
        | isTikzSource src,
          Just tf <- Map.lookup src tfMap ->
            case tikzFigureSvg fonts inp fontSize False (figAlt fig) tf of
              Left why -> (st, (b, Map.empty, [Left (diagnostic "G08810" Error sp why)]))
              Right bytes ->
                let (path, _, nextSt) = allocSvgPath st bytes
                 in (nextSt, (Block sp lbl lang (FigureBlock fig {figSource = FigureFile path}), Map.singleton path bytes, map Right (missingOf fonts fontSize sp tf)))
      BulletList items ->
        let (st', items') = mapAccumL (\s i -> let (s1, (bs1, m1, e1)) = rewriteBlocks fonts fontSize tfMap s (itemBlocks i) in (s1, (i {itemBlocks = bs1}, m1, e1))) st items
         in (st', (Block sp lbl lang (BulletList [i | (i, _, _) <- items']), Map.unions [m | (_, m, _) <- items'], concat [e | (_, _, e) <- items']))
      OrderedList items ->
        let (st', items') = mapAccumL (\s i -> let (s1, (bs1, m1, e1)) = rewriteBlocks fonts fontSize tfMap s (itemBlocks i) in (s1, (i {itemBlocks = bs1}, m1, e1))) st items
         in (st', (Block sp lbl lang (OrderedList [i | (i, _, _) <- items']), Map.unions [m | (_, m, _) <- items'], concat [e | (_, _, e) <- items']))
      DefList gs ->
        let (st', gs') = mapAccumL (\s g -> let (s1, rs) = mapAccumL (rewriteBlocks fonts fontSize tfMap) s (dgDefs g) in (s1, (g {dgDefs = [bs1 | (bs1, _, _) <- rs]}, Map.unions [m | (_, m, _) <- rs], concat [e | (_, _, e) <- rs]))) st gs
         in (st', (Block sp lbl lang (DefList [g | (g, _, _) <- gs']), Map.unions [m | (_, m, _) <- gs'], concat [e | (_, _, e) <- gs']))
      FrameBlock name held ->
        let (st', (bs', m', e')) = rewriteBlocks fonts fontSize tfMap st held
         in (st', (Block sp lbl lang (FrameBlock name bs'), m', e'))
      QuoteBlock held ->
        let (st', (bs', m', e')) = rewriteBlocks fonts fontSize tfMap st held
         in (st', (Block sp lbl lang (QuoteBlock bs'), m', e'))
      TocBlock d held ->
        let (st', (bs', m', e')) = rewriteBlocks fonts fontSize tfMap st (toList held)
         in (st', (Block sp lbl lang (TocBlock d (overTocBody (const bs') held)), m', e'))
      _ -> (st, (b, Map.empty, []))

allocSvgPath :: (Set.Set Text, Map Text ByteString) -> ByteString -> (Text, ByteString, (Set.Set Text, Map Text ByteString))
allocSvgPath (used, byPath) bytes =
  case [p | (p, b) <- Map.toList byPath, b == bytes] of
    p : _ -> (p, bytes, (used, byPath))
    [] ->
      let hex = TE.decodeUtf8 (hexLower (P.sha256 bytes))
          base = "images/golem-tikz/" <> hex
          candidates = (base <> ".svg") : [base <> "-" <> T.pack (show n) <> ".svg" | n <- [1 :: Int ..]]
          chosen = fromMaybe (base <> ".svg") (listToMaybe [c | c <- candidates, Set.notMember c used])
       in (chosen, bytes, (Set.insert chosen used, Map.insert chosen bytes byPath))

hexLower :: ByteString -> ByteString
hexLower = TE.encodeUtf8 . T.concatMap (\c -> let n = fromEnum c in T.pack [hexDigit (n `div` 16), hexDigit (n `mod` 16)]) . TE.decodeLatin1
  where
    hexDigit i
      | i < 10 = toEnum (fromEnum '0' + i)
      | otherwise = toEnum (fromEnum 'a' + i - 10)

-- | Convert a TikzFigure into PDF marks and used glyphs within a target rectangle.
tikzFigureMarks :: LoadedFonts -> (FileId -> Style) -> Bool -> Sp -> Rect -> TikzFigure -> ([P.Mark], [(P.FontRef, Int, Text, Rect)])
tikzFigureMarks fonts styleOf isScreen size (Rect rx ry rw rh) tf
  | tfWidth tf <= 0 || tfHeight tf <= 0 = ([], [])
  | otherwise =
      let sx = toRational (unSp rw) / toRational (tfWidth tf)
          sy = toRational (unSp rh) / toRational (tfHeight tf)
          ptX x = rx + Sp (round (toRational x * sx))
          ptY y = ry + rh - Sp (round (toRational y * sy))
          ptPt (x, y) = (ptX x, ptY y)
          scaleLen v = Sp (max 0 (round (toRational v * sx)))
          ref ix = P.FontRef (2 * ix)
          style = styleOf (tfFile tf)
          -- of an item: once one of its colours sets an overprint, the others set theirs back (root ADR 0837)
          toPdfColor inks (TikzColor (CmykColor c m y k) printPaint)
            | isScreen =
                let (r8, g8, b8) = Color.cmykPercentToRgb8 (div100 c, div100 m, div100 y, div100 k)
                 in P.SetRgbColor r8 g8 b8
            | Just (D.PrintInks plates stroke fill mode) <- printPaint =
                P.SetColor (P.PrintSwatch process [(P.SpotInk name alternate, amount) | (name, alternate, amount) <- plates] (P.Overprint stroke fill mode))
            | any (isJust . tcPrint) inks = P.SetColor (P.PrintSwatch process [] P.knockout)
            | otherwise = let (c', m', y', k') = process in P.SetColor (P.Swatch c' m' y' k')
            where
              process = (div100 c, div100 m, div100 y, div100 k)
          div100 v = round (fromIntegral v / 100 :: Rational)
          toPdfPath segs = P.Path (goSub Nothing segs)
          goSub cur = \case
            [] -> reverseSub cur []
            Move p : rest -> reverseSub cur (goSub (Just (ptPt p, [], False)) rest)
            Line p : rest -> case cur of
              Just (s, ps, cl) -> goSub (Just (s, P.LineTo (ptPt p) : ps, cl)) rest
              Nothing -> goSub (Just (ptPt p, [], False)) rest
            Curve a b c : rest -> case cur of
              Just (s, ps, cl) -> goSub (Just (s, P.CurveTo (ptPt a) (ptPt b) (ptPt c) : ps, cl)) rest
              Nothing -> goSub Nothing rest
            Close : rest -> case cur of
              Just (s, ps, _) -> reverseSub (Just (s, ps, True)) (goSub Nothing rest)
              Nothing -> goSub Nothing rest
          reverseSub Nothing acc = acc
          reverseSub (Just (s, ps, cl)) acc = P.SubPath s (reverse ps) cl : acc
          renderItem = \case
            PathItem tp ->
              let pdfPath = toPdfPath (tpShape tp)
                  ls = tpLineStyle tp
                  stroke =
                    P.Stroke
                      (scaleLen (tpWidth tp))
                      (case lsCap ls of TikzCapButt -> P.ButtCap; TikzCapRound -> P.RoundCap; TikzCapSquare -> P.SquareCap)
                      (case lsJoin ls of TikzJoinMiter -> P.MiterJoin; TikzJoinRound -> P.RoundJoin; TikzJoinBevel -> P.BevelJoin)
                  lineStroke = P.LineStroke stroke (map scaleLen (lsDash ls)) (scaleLen (lsDashPhase ls))
                  itemColor = toPdfColor (mapMaybe ($ tp) [tpFill, tpStroke])
                  fillMarks = case tpFill tp of
                    Nothing -> []
                    Just c -> [itemColor c, P.FilledPath P.NonZero pdfPath]
                  strokeMarks = case tpStroke tp of
                    Nothing -> []
                    Just c -> [itemColor c, P.StrokedPath lineStroke pdfPath]
                  bodyMarks =
                    [P.SetOpacity (toRational (tpOpacity tp)) | tpOpacity tp < 1]
                      <> fillMarks
                      <> strokeMarks
                  clipped = case tpClip tp of
                    [] -> bodyMarks
                    cs -> [P.ClippedPath (toPdfPath cs) bodyMarks]
               in ([P.Saved clipped], [])
            LabelItem tl ->
              let (lx, ly) = tlAt tl
                  ox = ptX lx
                  oy = ptY ly
                  styleColor run = lkColor (typeLook style size (lrStyle run)) >>= tikzColorOf True style
                  itemColor = toPdfColor (tlColor tl : mapMaybe styleColor (filter styledRun (tlContent tl)))
                  (_, drawnRuns) = mapAccumL drawRun ox (tlContent tl)
                  (lMarks, lUses) = unzip drawnRuns
                  drawRun before run =
                    let scaledPt = Sp (round (toRational (unSp size) * (sy / 65536) * toRational (lrScale run)))
                        start = maybe before (\x -> ox + Sp (round (toRational x * sx))) (lrX run)
                        at = zwToSp scaledPt
                        placed = placePart start at (labelPiece fonts style (lrPart run))
                     in case lrPart run of
                          Literal txt | styledRun run -> styledMarks start (typeLook style scaledPt (lrStyle run)) txt
                          _ -> (ppEnd placed, (partMarks at placed, partUses scaledPt at placed))
                  -- as the body sets it, in the colour of its style (root ADR 0805)
                  styledMarks start look txt =
                    let (width, gs) = typeGlyphs fonts look txt
                        colour = lkColor look >>= tikzColorOf True style
                        placed = [(g, start + fst (tgAt g), oy + snd (tgAt g)) | g <- gs]
                     in ( start + width,
                          ( [itemColor c | Just c <- [colour]]
                              <> [typeMark (ref (tgFace g)) (lfCode fonts (tgFace g) (tgGlyph g)) g x y | (g, x, y) <- placed]
                              <> [itemColor (tlColor tl) | isJust colour],
                            [(ref (tgFace g), tgGlyph g, tgText g, Rect x oy (tgSize g) (tgSize g)) | (g, x, _) <- placed]
                          )
                        )
                  placeOf at start (gx, gy) = (start + at gx, oy + at gy)
                  partMarks at placed =
                    [ case item of
                        PlacedGlyph start (gx, gy) (dx, dy) s face g _ _ ->
                          let (x, y) = placeOf at start (gx, gy) in P.GlyphRun (ref face) (at s) [(lfCode fonts face g, x + at dx, y + at dy)]
                        PlacedRule start x y w h -> let (left, bottom) = placeOf at start (x, y) in P.Rule (Rect left bottom (at w) (at h))
                    | item <- ppItems placed
                    ]
                  partUses scaledPt at placed =
                    [ let (x, y) = placeOf at start g in (ref face, gid, t, Rect x y (at s) (at s))
                    | PlacedGlyph start g _ s face gid t _ <- ppItems placed
                    ]
                      <> [(ref face, 0, T.singleton c, Rect (ppStart placed) oy scaledPt scaledPt) | (face, c) <- ppMissing placed]
                  inked =
                    [P.SetOpacity (toRational (tlOpacity tl)) | tlOpacity tl < 1]
                      <> [itemColor (tlColor tl)]
                      <> map (turnedMark (tlMatrix tl) (ox, oy)) (concat lMarks)
                  marks' = case tlClip tl of
                    [] -> inked
                    cs -> [P.ClippedPath (toPdfPath cs) inked]
               in ([P.Saved marks'], [(f, g, t, turnedBounds (tlMatrix tl) (ox, oy) at) | (f, g, t, at) <- concat lUses])
          rendered = map renderItem (tfItems tf)
       in (concatMap fst rendered, concatMap snd rendered)

-- | The mark of a glyph in a look: what the body draws, with its synthetic bold and slant (root ADR 0805).
typeMark :: P.FontRef -> Int -> TypeGlyph -> Sp -> Sp -> P.Mark
typeMark f code g x y
  | tgStretch g /= 1 = P.TransformedGlyphRun f (tgSize g) (tgStroke g) [((tgStretch g, 0, tgSlant g, 1), code, x, y)]
  | tgSlant g /= 0 || tgStroke g > 0 = P.StyledGlyphRun (P.RunStyle 1000 False (tgSlant g) (tgStroke g)) f (tgSize g) [(code, x, y)]
  | otherwise = P.GlyphRun f (tgSize g) [(code, x, y)]

{- | The lines that are too long for the @text width@ of their node, in a
picture drawn at a width: by how much, and the statement of the node
(root ADR 0805).
-}
tikzOverfulls :: Sp -> TikzFigure -> [(Sp, SrcSpan)]
tikzOverfulls width tf = [(Sp (max 1 (round (toRational over * toRational (unSp width) / toRational (tfWidth tf)))), at) | tfWidth tf > 0, (at, over) <- tfOverfull tf]

-- | A mark of an upright label turned and scaled about the start of its line.
turnedMark :: (Double, Double, Double, Double) -> (Sp, Sp) -> P.Mark -> P.Mark
turnedMark m start mark
  | m == (1, 0, 0, 1) = mark
  | otherwise = case mark of
      P.StyledGlyphRun (P.RunStyle _ _ slant stroke) f size gs -> transformed f size stroke [((1, 0, slant, 1), g, x, y) | (g, x, y) <- gs]
      P.TransformedGlyphRun f size stroke gs -> transformed f size stroke gs
      P.GlyphRun f size gs -> P.TransformedGlyphRun f size 0 [((toRational a, toRational b, toRational c, toRational d), g, x', y') | (g, x, y) <- gs, let (x', y') = turn (x, y)]
      P.Rule at | p : ps <- map turn (rectCorners at) -> P.FilledPath P.NonZero (P.Path [P.SubPath p (map P.LineTo ps) True])
      _ -> mark
  where
    (a, b, c, d) = m
    turn = turnedPoint m start
    -- the width of a stroke is not of the text matrix but of the page
    transformed f size stroke gs = P.TransformedGlyphRun f size (Sp (round (toRational (unSp stroke) * toRational (scaleOf m)))) [(inner (toRational a, toRational b, toRational c, toRational d) g, code, x', y') | (g, code, x, y) <- gs, let (x', y') = turn (x, y)]
    inner (a', b', c', d') (e, f, g, h) = (a' * e + c' * f, b' * e + d' * f, a' * g + c' * h, b' * g + d' * h)

-- | How much a matrix scales a length, the same in all directions.
scaleOf :: (Double, Double, Double, Double) -> Double
scaleOf (a, b, c, d) = sqrt (abs (a * d - b * c))

turnedPoint :: (Double, Double, Double, Double) -> (Sp, Sp) -> (Sp, Sp) -> (Sp, Sp)
turnedPoint (a, b, c, d) (x0, y0) (x, y) = (x0 + part a c, y0 + part b d)
  where
    part along up = Sp (round (toRational along * toRational (unSp (x - x0)) + toRational up * toRational (unSp (y - y0))))

turnedBounds :: (Double, Double, Double, Double) -> (Sp, Sp) -> Rect -> Rect
turnedBounds m start at
  | m == (1, 0, 0, 1) = at
  | otherwise = Rect left bottom (maximum xs - left) (maximum ys - bottom)
  where
    (xs, ys) = unzip (map (turnedPoint m start) (rectCorners at))
    (left, bottom) = (minimum xs, minimum ys)

rectCorners :: Rect -> [(Sp, Sp)]
rectCorners (Rect x y w h) = [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]

-- | Render a TikzFigure to SVG bytes, outlining text and math glyphs as paths (root ADR 0642), upright or turned a quarter clockwise (root ADR 0786).
tikzFigureSvg :: LoadedFonts -> PdfInput -> Sp -> Bool -> Text -> TikzFigure -> Either Text ByteString
tikzFigureSvg fonts inp size turned alt tf = do
  itemsSvg <- zipWithM' renderSvgItem [0 :: Int ..] (tfItems tf)
  let drawn = T.concat itemsSvg
      (width, height)
        | turned = (tfHeight tf, tfWidth tf)
        | otherwise = (tfWidth tf, tfHeight tf)
      body
        | turned = "<g transform=\"translate(" <> fmtD width <> " 0) rotate(90)\">" <> drawn <> "</g>"
        | otherwise = drawn
      wrapped =
        if T.null alt
          then body
          else "<g><desc>" <> escapeXml alt <> "</desc>" <> body <> "</g>"
      svg =
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\""
          <> fmtD width
          <> "pt\" height=\""
          <> fmtD height
          <> "pt\" viewBox=\"0 0 "
          <> fmtD width
          <> " "
          <> fmtD height
          <> "\">"
          <> wrapped
          <> "</svg>"
  pure (TE.encodeUtf8 svg)
  where
    style = docStyle inp (tfFile tf)
    pt = realToFrac (fromSp Pt size) :: Double
    zipWithM' = zipWithM
    fmtD d = showRationalDigits 6 (toRational d)
    rgbAttr (TikzColor (CmykColor c m y k) _) =
      let (r8, g8, b8) = Color.cmykPercentToRgb8 (round (fromIntegral c / 100 :: Rational), round (fromIntegral m / 100 :: Rational), round (fromIntegral y / 100 :: Rational), round (fromIntegral k / 100 :: Rational))
       in "rgb(" <> T.intercalate "," (map (T.pack . show) [r8, g8, b8]) <> ")"
    segD = \case
      Move (x, y) -> "M " <> fmtD x <> " " <> fmtD y
      Line (x, y) -> "L " <> fmtD x <> " " <> fmtD y
      Curve (x1, y1) (x2, y2) (x3, y3) ->
        "C " <> fmtD x1 <> " " <> fmtD y1 <> " " <> fmtD x2 <> " " <> fmtD y2 <> " " <> fmtD x3 <> " " <> fmtD y3
      Close -> "Z"
    renderSvgItem idx = \case
      PathItem tp ->
        let ls = tpLineStyle tp
            op = tpOpacity tp
            fillPart = case tpFill tp of
              Nothing -> " fill=\"none\""
              Just c -> " fill=\"" <> rgbAttr c <> "\"" <> (if op < 1 then " fill-opacity=\"" <> fmtD op <> "\"" else "")
            strokePart = case tpStroke tp of
              Nothing -> " stroke=\"none\""
              Just c ->
                " stroke=\""
                  <> rgbAttr c
                  <> "\" stroke-width=\""
                  <> fmtD (tpWidth tp)
                  <> "\" stroke-linecap=\""
                  <> (case lsCap ls of TikzCapButt -> "butt"; TikzCapRound -> "round"; TikzCapSquare -> "square")
                  <> "\" stroke-linejoin=\""
                  <> (case lsJoin ls of TikzJoinMiter -> "miter"; TikzJoinRound -> "round"; TikzJoinBevel -> "bevel")
                  <> "\""
                  <> (if null (lsDash ls) then "" else " stroke-dasharray=\"" <> T.intercalate " " (map fmtD (lsDash ls)) <> "\" stroke-dashoffset=\"" <> fmtD (lsDashPhase ls) <> "\"")
                  <> (if op < 1 then " stroke-opacity=\"" <> fmtD op <> "\"" else "")
            pathEl = "<path d=\"" <> T.intercalate " " (map segD (tpShape tp)) <> "\"" <> fillPart <> strokePart <> "/>"
         in Right (clippedBy idx (tpClip tp) pathEl)
      LabelItem tl -> clippedBy idx (tlClip tl) <$> runPaths tl (labelInk tl) (fst (tlAt tl)) (tlContent tl)
    clippedBy idx clip el = case clip of
      [] -> el
      cs ->
        let cid = "tikz-clip-" <> T.pack (show idx)
         in "<defs><clipPath id=\"" <> cid <> "\"><path d=\"" <> T.intercalate " " (map segD cs) <> "\"/></clipPath></defs><g clip-path=\"url(#" <> cid <> ")\">" <> el <> "</g>"
    -- where a point of the upright label goes, and how its type is filled
    labelInk tl =
      let (x0, y0) = tlAt tl
          (a, b, c, d) = tlMatrix tl
          turn (x, y)
            | tlMatrix tl == (1, 0, 0, 1) = (x, y)
            | otherwise = (x0 + a * (x - x0) + c * (y0 - y), y0 - (b * (x - x0) + d * (y0 - y)))
       in (y0, turn, inkOf "fill" tl (tlColor tl))
    inkOf name tl color = " " <> name <> "=\"" <> rgbAttr color <> "\"" <> (if tlOpacity tl < 1 then " " <> name <> "-opacity=\"" <> fmtD (tlOpacity tl) <> "\"" else "")
    runPaths _ _ _ [] = Right ""
    runPaths tl ink@(ly, turn, _) before (run : rest) = do
      (end, paths) <- case lrPart run of
        -- as the body sets it, in the colour of its style (root ADR 0805)
        Literal txt | styledRun run -> do
          let look = typeLook style (Sp (round (toRational (unSp size) * toRational (lrScale run)))) (lrStyle run)
              (width, gs) = typeGlyphs fonts look txt
              color = fromMaybe (tlColor tl) (lkColor look >>= tikzColorOf False style)
              points = realToFrac . fromSp Pt :: Sp -> Double
              strokeOf g
                | tgStroke g > 0 = inkOf "stroke" tl color <> " stroke-width=\"" <> fmtD (points (tgStroke g) * scaleOf (tlMatrix tl)) <> "\""
                | otherwise = ""
          (,) (start + points width) <$> mapM (\g -> glyphPath (tgStretch g, tgSlant g) (ly, turn, inkOf "fill" tl color <> strokeOf g) (start + points (fst (tgAt g))) (ly - points (snd (tgAt g))) (points (tgSize g)) (0, 0) (tgFace g) (tgGlyph g) (tgText g)) gs
        part -> do
          let placed = placePart start (\r -> realToFrac r * emPt) (labelPiece fonts style part)
          (,) (ppEnd placed) <$> mapM (itemPath ink ly emPt) (ppItems placed)
      more <- runPaths tl ink end rest
      pure (T.concat paths <> more)
      where
        emPt = lrScale run * pt
        start = maybe before (fst (tlAt tl) +) (lrX run)
    itemPath ink@(_, turn, fill) oy emPt = \case
      PlacedGlyph start (x, y) offset s face g t _ ->
        glyphPath (1, 0) ink (start + realToFrac x * emPt) (oy - realToFrac y * emPt) (realToFrac s * emPt) offset face g t
      PlacedRule start x y w h ->
        let (left, top, width, height) = (start + realToFrac x * emPt, oy - realToFrac (y + h) * emPt, realToFrac w * emPt, realToFrac h * emPt)
            corners = [(left, top), (left + width, top), (left + width, top + height), (left, top + height)]
         in Right $
              if map turn corners == corners
                then "<rect x=\"" <> fmtD left <> "\" y=\"" <> fmtD top <> "\" width=\"" <> fmtD width <> "\" height=\"" <> fmtD height <> "\"" <> fill <> "/>"
                else "<path d=\"M " <> T.intercalate " L " [fmtD px <> " " <> fmtD py | (px, py) <- map turn corners] <> " Z\"" <> fill <> "/>"
    -- a glyph drawn out along the line and slanted
    glyphPath :: (Rational, Rational) -> (Double, (Double, Double) -> (Double, Double), Text) -> Double -> Double -> Double -> (Rational, Rational) -> Int -> Int -> Text -> Either Text Text
    glyphPath (stretch, slant) (_, turn, fill) x baseline scalePt (ox, oy) face gid txt =
      case lfGlyphOutline fonts face gid of
        OutlinePath segs ->
          let at (ex, ey) = turn (x + (realToFrac ox + realToFrac (if (stretch, slant) == (1, 0) then ex else stretch * ex + slant * ey)) * scalePt, baseline - (realToFrac oy + realToFrac ey) * scalePt)
              ds = outlineSegs at segs
           in if null ds then Right "" else Right ("<path d=\"" <> T.intercalate " " ds <> "\"" <> fill <> "/>")
        OutlineUnconvertible _ -> Left ("グリフの輪郭を取れません: " <> txt)
        OutlineReadFailure -> Left ("グリフの輪郭を読み取れません: " <> txt)
    outlineSegs at = go (0, 0)
      where
        go _ [] = []
        go cur (s : rest) = case s of
          OutlineMove (px, py) ->
            let (ax, ay) = at (px, py)
             in ("M " <> fmtD ax <> " " <> fmtD ay) : go (px, py) rest
          OutlineLine (px, py) ->
            let (ax, ay) = at (px, py)
             in ("L " <> fmtD ax <> " " <> fmtD ay) : go (px, py) rest
          OutlineQuad (cx, cy) (px, py) ->
            let mix a b = a + 2 / 3 * (b - a)
                (c1x, c1y) = at (mix (fst cur) cx, mix (snd cur) cy)
                (c2x, c2y) = at (mix px cx, mix py cy)
                (ax, ay) = at (px, py)
             in ("C " <> fmtD c1x <> " " <> fmtD c1y <> " " <> fmtD c2x <> " " <> fmtD c2y <> " " <> fmtD ax <> " " <> fmtD ay) : go (px, py) rest
          OutlineCubic (c1x, c1y) (c2x, c2y) (px, py) ->
            let (a1x, a1y) = at (c1x, c1y)
                (a2x, a2y) = at (c2x, c2y)
                (ax, ay) = at (px, py)
             in ("C " <> fmtD a1x <> " " <> fmtD a1y <> " " <> fmtD a2x <> " " <> fmtD a2y <> " " <> fmtD ax <> " " <> fmtD ay) : go (px, py) rest
          OutlineClose -> "Z" : go cur rest
    escapeXml = T.concatMap $ \case
      '<' -> "&lt;"
      '>' -> "&gt;"
      '&' -> "&amp;"
      c -> T.singleton c
