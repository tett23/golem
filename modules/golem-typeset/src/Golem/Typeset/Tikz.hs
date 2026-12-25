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
    tikzFigureMarks,
    tikzFigureSvg,
  )
where

import Control.Monad (zipWithM)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Either (partitionEithers)
import Data.List (mapAccumL, nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, listToMaybe, mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble (Book (..), LinePicture (..), bookTexts)
import Golem.Color qualified as Color
import Golem.Doc.IR
import Golem.Doc.Made (documentPictures, pictureKey)
import Golem.Font (GlyphOutline (..), OutlineSegment (..))
import Golem.LayoutSpec (PageGeometry (..), pageGeometry)
import Golem.Length (Sp (..), Unit (Pt), fromSp, zwToSp)
import Golem.Length.Decimal (showRationalDigits)
import Golem.Math.Layout qualified as ML
import Golem.Math.Syntax (Macro, MathDiag (..), mathDiagnostic, mathExprToNodes, nodesToMathExpr, parseMathWithDiags, parseStyleMacros)
import Golem.Pdf qualified as P
import Golem.Pdf.Rect (Rect (..))
import Golem.Project.Style.Types (Style (..), Swatch (..))
import Golem.Syntax (Diagnostic, FileId (..), Severity (Error), SrcSpan (..), diagnostic, mkSpan)
import Golem.Tikz
import Golem.Tikz.IR
import Golem.Typeset.Fonts (FontProvider, LoadedFonts (..), PdfInput (..), Shaped (..), Shaping (..), bodyRole, loadPdfFonts)
import Golem.Typeset.Math (mathFontOf)

tikzPrefix :: Text
tikzPrefix = "golem-tikz:"

tikzSource :: Int -> Text
tikzSource n = tikzPrefix <> T.pack (show n)

isTikzSource :: Text -> Bool
isTikzSource = T.isPrefixOf tikzPrefix

tikzColorOf :: Style -> Text -> Maybe CmykColor
tikzColorOf style name = case Map.lookup name (stSwatches style) of
  Just (Swatch (c, m, y, k)) -> Just (CmykColor (c * 100) (m * 100) (y * 100) (k * 100))
  Nothing -> Nothing

tikzEnv :: LoadedFonts -> Style -> Sp -> TikzEnv
tikzEnv fonts style size =
  TikzEnv
    { teColor = tikzColorOf style,
      teNode = measureNode fonts style size,
      teFontSize = realToFrac (fromSp Pt size),
      teStyles = stTikzStyles style
    }

measureNode :: LoadedFonts -> Style -> Sp -> [LabelRun] -> NodeBox
measureNode fonts style size runs =
  let boxes = [let (w', h', d') = measurePart part in (scale * w', scale * h', scale * d') | LabelRun scale part <- runs]
      w = sum [bw | (bw, _, _) <- boxes]
      h = maximum (0 : [bh | (_, bh, _) <- boxes])
      d = maximum (0 : [bd | (_, _, bd) <- boxes])
   in NodeBox w h d
  where
    pt = realToFrac (fromSp Pt size) :: Double
    macros = fst (parseStyleMacros (stMathMacros style))
    shaping = Shaping (bodyRole style) False [] False
    measurePart = \case
      Literal "" -> (0, 0, 0)
      Literal s ->
        let gs = lfShape fonts shaping s
            w = sum (map (realToFrac . shAdvance) gs) * pt
         in (w, 0.75 * pt, 0.25 * pt)
      Formula tex -> case mathFontOf fonts (bodyRole style) of
        Nothing ->
          let gs = lfShape fonts shaping tex
              w = sum (map (realToFrac . shAdvance) gs) * pt
           in (w, 0.75 * pt, 0.25 * pt)
        Just mf ->
          let (nodes, _) = parseMathWithDiags macros tex
              box = ML.layoutInline mf (mathExprToNodes (nodesToMathExpr nodes))
           in (realToFrac (ML.bW box) * pt, realToFrac (ML.bH box) * pt, realToFrac (ML.bD box) * pt)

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

{- | Compile all FigureTikz in a Book, replacing them with FigureFile
"golem-tikz:N", and the pictures in the lines (root ADR 0786), whose
drawings are by their names and whose sizes the book takes.
-}
tikzBook :: LoadedFonts -> Style -> Sp -> Book -> Either [Diagnostic] (Book, Map Text TikzFigure)
tikzBook fonts style size book =
  case concat errors <> lineErrors of
    [] -> Right (book {bookDocs = docs, bookLinePictures = Map.map (linePicture size) lines'}, Map.union lines' (Map.fromList (concat figs)))
    ds -> Left ds
  where
    env = tikzEnv fonts style size
    macros = fst (parseStyleMacros (stMathMacros style))
    (lines', lineErrors) = foldl' line (Map.empty, []) (concatMap documentPictures (bookTexts book))
    line (done, es) (body, opts)
      | Map.member key done = (done, es)
      | otherwise = case compileInlineTikz env opts body of
          Left tds -> (done, es <> map tikzDiagnostic tds)
          Right tf -> (Map.insert key tf done, es <> formulaErrors macros body tf)
      where
        key = pictureKey body opts
    tikzDiagnostic d = diagnostic (tdCode d) Error (tdSpan d) (tdMessage d)
    (docs, figs, errors) = unzip3 (snd (mapAccumL doc 1 (bookDocs book)))
    doc k (Document fid bs) = let (k', (bs', fs, es)) = blocks k bs in (k', (Document fid bs', fs, es))
    blocks k bs =
      let (k', rs) = mapAccumL block k bs
       in (k', ([b | (b, _, _) <- rs], concat [f | (_, f, _) <- rs], concat [e | (_, _, e) <- rs]))
    block k b@(Block sp lbl lang body) = case body of
      FigureBlock fig@Figure {figSource = FigureTikz bodyLines mOpts} ->
        case compileTikz env mOpts bodyLines of
          Left tds ->
            let ds = map tikzDiagnostic tds
             in (k, (b, [], ds))
          Right tf ->
            let src = tikzSource k
             in (k + 1, (Block sp lbl lang (FigureBlock fig {figSource = FigureFile src}), [(src, tf)], formulaErrors macros bodyLines tf))
      BulletList items -> let (k', (is, f, e)) = listItems k items in (k', (Block sp lbl lang (BulletList is), f, e))
      OrderedList items -> let (k', (is, f, e)) = listItems k items in (k', (Block sp lbl lang (OrderedList is), f, e))
      DefList gs ->
        let (k', rs) = mapAccumL (\j g -> mapAccumL blocks j (dgDefs g)) k gs
         in (k', (Block sp lbl lang (DefList [g {dgDefs = [x | (x, _, _) <- r]} | (g, r) <- zip gs rs]), concat [f | r <- rs, (_, f, _) <- r], concat [e | r <- rs, (_, _, e) <- r]))
      FrameBlock name held ->
        let (k', (bs', f, e)) = blocks k held
         in (k', (Block sp lbl lang (FrameBlock name bs'), f, e))
      QuoteBlock held ->
        let (k', (bs', f, e)) = blocks k held
         in (k', (Block sp lbl lang (QuoteBlock bs'), f, e))
      _ -> (k, (b, [], []))
    listItems k items =
      let (k', rs) = mapAccumL (\j i -> blocks j (itemBlocks i)) k items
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
    | tex <- nub [t | LabelItem l <- tfItems tf, Formula t <- map lrPart (tlContent l)],
      let (_, diags) = parseMathWithDiags macros tex,
      not (null diags),
      let (place, exact) = placeOf tex,
      found <- if exact then diags else [d {mdSpan = (0, spanEnd place - spanStart place)} | d <- diags]
    ]
  where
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
          (drawn, tfMap) <- tikzBook fonts (piStyle inp) (pgFontSize geom) book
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
    style = piStyle inp
    missingOf fonts fontSize at tf =
      [ (at, t, fst (lfFaceFile fonts (ix `div` 2)))
      | (P.FontRef ix, 0, t, _) <- snd (tikzFigureMarks fonts style False fontSize (Rect 0 0 (ptToSp (tfWidth tf)) (ptToSp (tfHeight tf))) tf)
      ]
    ptToSp pt = Sp (round (pt * 65536))
    -- a picture in a line, also turned as a whole in a vertical book (root ADR 0786); its words are on its element
    lineImage fonts geom st (key, turned, tf) = case tikzFigureSvg fonts style (pgFontSize geom) turned "" tf of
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
            case tikzFigureSvg fonts style fontSize False (figAlt fig) tf of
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
tikzFigureMarks :: LoadedFonts -> Style -> Bool -> Sp -> Rect -> TikzFigure -> ([P.Mark], [(P.FontRef, Int, Text, Rect)])
tikzFigureMarks fonts style isScreen size (Rect rx ry rw rh) tf
  | tfWidth tf <= 0 || tfHeight tf <= 0 = ([], [])
  | otherwise =
      let sx = toRational (unSp rw) / toRational (tfWidth tf)
          sy = toRational (unSp rh) / toRational (tfHeight tf)
          ptX x = rx + Sp (round (toRational x * sx))
          ptY y = ry + rh - Sp (round (toRational y * sy))
          ptPt (x, y) = (ptX x, ptY y)
          scaleLen v = Sp (max 0 (round (toRational v * sx)))
          ref ix = P.FontRef (2 * ix)
          macros = fst (parseStyleMacros (stMathMacros style))
          shaping = Shaping (bodyRole style) False [] False
          toPdfColor (CmykColor c m y k)
            | isScreen =
                let (r8, g8, b8) = Color.cmykPercentToRgb8 (div100 c, div100 m, div100 y, div100 k)
                 in P.SetRgbColor r8 g8 b8
            | otherwise = P.SetColor (P.Swatch (div100 c) (div100 m) (div100 y) (div100 k))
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
                  fillMarks = case tpFill tp of
                    Nothing -> []
                    Just c -> [toPdfColor c, P.FilledPath P.NonZero pdfPath]
                  strokeMarks = case tpStroke tp of
                    Nothing -> []
                    Just c -> [toPdfColor c, P.StrokedPath lineStroke pdfPath]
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
                  stepLabel (curX, accM, accU) (LabelRun scale part) =
                    let (nextX, marks, uses) = partMarks curX (Sp (round (toRational (unSp size) * (sy / 65536) * toRational scale))) part
                     in (nextX, accM <> marks, accU <> uses)
                  partMarks curX scaledPt = \case
                    Literal txt ->
                      let gs = lfShape fonts shaping txt
                          placed = scanl (\x g -> x + zwToSp scaledPt (shAdvance g)) curX gs
                          nextX = foldl (\_ x -> x) curX placed
                          marks =
                            [ P.GlyphRun
                                (ref (shFace g))
                                scaledPt
                                [(lfCode fonts (shFace g) (shGlyph g), x + zwToSp scaledPt (fst (shOffset g)), oy + zwToSp scaledPt (snd (shOffset g)))]
                            | (g, x) <- zip gs placed
                            ]
                          uses =
                            [ (ref (shFace g), shGlyph g, shText g, Rect x oy scaledPt scaledPt)
                            | (g, x) <- zip gs placed
                            ]
                       in (nextX, marks, uses)
                    Formula tex -> case mathFontOf fonts (bodyRole style) of
                      Nothing -> partMarks curX scaledPt (Literal tex)
                      Just mf ->
                        let (nodes, _) = parseMathWithDiags macros tex
                            box = ML.layoutInline mf (mathExprToNodes (nodesToMathExpr nodes))
                            at = zwToSp scaledPt
                            mMarks =
                              mapMaybe
                                ( \case
                                    ML.IGlyph x y s face g -> Just (P.GlyphRun (ref face) (at s) [(lfCode fonts face g, curX + at x, oy + at y)])
                                    ML.IRule x y w h -> Just (P.Rule (Rect (curX + at x) (oy + at y) (at w) (at h)))
                                    ML.INotdef x y s face _ -> Just (P.GlyphRun (ref face) (at s) [(lfCode fonts face 0, curX + at x, oy + at y)])
                                    ML.IMissing _ -> Nothing
                                )
                                (ML.bItems box)
                            mUses =
                              [ (ref face, g, t, Rect (curX + at x) (oy + at y) (at s) (at s))
                              | (x, y, s, face, g, t) <- mathGlyphs box
                              ]
                                <> [(ref (ML.mfFace mf), 0, T.singleton c, Rect curX oy scaledPt scaledPt) | c <- ML.missingChars box]
                         in (curX + at (ML.bW box), mMarks, mUses)
                  (_, lMarks, lUses) = foldl stepLabel (ox, [], []) (tlContent tl)
                  inked =
                    [P.SetOpacity (toRational (tlOpacity tl)) | tlOpacity tl < 1]
                      <> [toPdfColor (tlColor tl)]
                      <> map (turnedMark (tlMatrix tl) (ox, oy)) lMarks
                  marks' = case tlClip tl of
                    [] -> inked
                    cs -> [P.ClippedPath (toPdfPath cs) inked]
               in ([P.Saved marks'], [(f, g, t, turnedBounds (tlMatrix tl) (ox, oy) at) | (f, g, t, at) <- lUses])
          rendered = map renderItem (tfItems tf)
       in (concatMap fst rendered, concatMap snd rendered)

-- | A mark of an upright label turned and scaled about the start of its line.
turnedMark :: (Double, Double, Double, Double) -> (Sp, Sp) -> P.Mark -> P.Mark
turnedMark m start mark
  | m == (1, 0, 0, 1) = mark
  | otherwise = case mark of
      P.GlyphRun f size gs -> P.TransformedGlyphRun f size 0 [((toRational a, toRational b, toRational c, toRational d), g, x', y') | (g, x, y) <- gs, let (x', y') = turn (x, y)]
      P.Rule at | p : ps <- map turn (rectCorners at) -> P.FilledPath P.NonZero (P.Path [P.SubPath p (map P.LineTo ps) True])
      _ -> mark
  where
    (a, b, c, d) = m
    turn = turnedPoint m start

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
tikzFigureSvg :: LoadedFonts -> Style -> Sp -> Bool -> Text -> TikzFigure -> Either Text ByteString
tikzFigureSvg fonts style size turned alt tf = do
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
    pt = realToFrac (fromSp Pt size) :: Double
    macros = fst (parseStyleMacros (stMathMacros style))
    shaping = Shaping (bodyRole style) False [] False
    zipWithM' = zipWithM
    fmtD d = showRationalDigits 6 (toRational d)
    rgbAttr (CmykColor c m y k) =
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
      LabelItem tl -> clippedBy idx (tlClip tl) <$> runPaths (labelInk tl) (fst (tlAt tl)) (tlContent tl)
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
       in (y0, turn, " fill=\"" <> rgbAttr (tlColor tl) <> "\"" <> (if tlOpacity tl < 1 then " fill-opacity=\"" <> fmtD (tlOpacity tl) <> "\"" else ""))
    runPaths _ _ [] = Right ""
    runPaths ink@(ly, _, _) curX (LabelRun scale part : rest) = case part of
      Literal txt -> do
        let gs = lfShape fonts shaping txt
            starts = scanl (+) curX (map (\g -> realToFrac (shAdvance g) * emPt) gs)
        paths <- mapM (\(g, x) -> glyphPath ink x ly emPt (shOffset g) (shFace g) (shGlyph g) (shText g)) (zip gs starts)
        more <- runPaths ink (foldl (\_ x -> x) curX starts) rest
        pure (T.concat paths <> more)
      Formula tex -> case mathFontOf fonts (bodyRole style) of
        Nothing -> runPaths ink curX (LabelRun scale (Literal tex) : rest)
        Just mf -> do
          let (nodes, _) = parseMathWithDiags macros tex
              box = ML.layoutInline mf (mathExprToNodes (nodesToMathExpr nodes))
          paths <- mapM (boxItemPath ink curX ly emPt) (ML.bItems box)
          more <- runPaths ink (curX + realToFrac (ML.bW box) * emPt) rest
          pure (T.concat paths <> more)
      where
        emPt = scale * pt
    boxItemPath ink@(_, turn, fill) ox oy emPt = \case
      ML.IGlyph x y s face g ->
        glyphPath ink (ox + realToFrac x * emPt) (oy - realToFrac y * emPt) (realToFrac s * emPt) (0 :: Double, 0 :: Double) face g ""
      ML.IRule x y w h ->
        let (left, top, width, height) = (ox + realToFrac x * emPt, oy - realToFrac (y + h) * emPt, realToFrac w * emPt, realToFrac h * emPt)
            corners = [(left, top), (left + width, top), (left + width, top + height), (left, top + height)]
         in Right $
              if map turn corners == corners
                then "<rect x=\"" <> fmtD left <> "\" y=\"" <> fmtD top <> "\" width=\"" <> fmtD width <> "\" height=\"" <> fmtD height <> "\"" <> fill <> "/>"
                else "<path d=\"M " <> T.intercalate " L " [fmtD px <> " " <> fmtD py | (px, py) <- map turn corners] <> " Z\"" <> fill <> "/>"
      ML.INotdef x y s face t ->
        glyphPath ink (ox + realToFrac x * emPt) (oy - realToFrac y * emPt) (realToFrac s * emPt) (0 :: Double, 0 :: Double) face 0 t
      ML.IMissing _ -> Right ""
    glyphPath (_, turn, fill) x baseline scalePt (ox, oy) face gid txt =
      case lfGlyphOutline fonts face gid of
        OutlinePath segs ->
          let at (ex, ey) = turn (x + (realToFrac ox + realToFrac ex) * scalePt, baseline - (realToFrac oy + realToFrac ey) * scalePt)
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
