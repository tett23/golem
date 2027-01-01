{- | The math font from the loaded fonts, and the boxes of inline and display
formulas (root ADR 0640, root ADR 0643).

The math glyphs and OpenType @MATH@ table come from the Latin face of the
@[fonts.math]@ role; @\\text{...}@ runs are shaped in the surrounding role.
-}
module Golem.Typeset.Math
  ( mathFontOf,
    mathTableDiagnostics,
    inlineMathBoxOf,
    mathMetricsEm,
    mathSlotKey,
    decodeMathSlot,
    displayMathBox,
    phantomMathBox,
    numberMathBox,
    undecidedGlyphs,
    mathBoxDisplayPosition,
    mathBoxAltText,
    mathBoxSourceText,
    inlineMathPieces,
  )
where

import Data.Char (isAscii, isDigit)
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Read qualified as TR
import Golem.Doc.IR (MathExpr, MathRow (..))
import Golem.Font
import Golem.Layout.KnuthPlass (MathBox (..))
import Golem.Math.Layout
import Golem.Math.Syntax (Node (NText), mathExprToNodes, mathExprToTex)
import Golem.Project.Style.Types (Style)
import Golem.Syntax (Diagnostic, FileId, Severity (Error), diagnostic, mkSpan)
import Golem.Typeset.Fonts
import Golem.Unicode.Undecided (undecidedMark, withQuestionMarks)

-- | The math font, if the role @math@ has a Latin face with an OpenType @MATH@ table.
mathFontOf :: LoadedFonts -> Text -> Maybe MathFont
mathFontOf fonts role = do
  face <- listToMaybe [shFace g | g <- lfShape fonts (Shaping "math" False [] False) "x"]
  font <- lfFontOf fonts face
  table <- fontMathTable font
  let upem = fontUnitsPerEm font
      em :: Int -> Rational
      em v = toInteger v % toInteger upem
      glyphOf lvl c =
        case shapeUnits font (ShapeRequest (T.singleton c) "Zmth" "" Horizontal ["ssty=" <> T.pack (show lvl) | lvl > 0]) of
          [(g, _, _)] | g /= 0 -> Just g
          _ -> Nothing
      metrics g = case glyphMetrics font g of
        Just m -> let (x0, y0, x1, y1) = gmBBox m in (em (gmAdvance m), (em x0, em y0, em x1, em y1))
        Nothing -> (0, (0, 0, 0, 0))
      textGlyphs t =
        [ (shFace s, shGlyph s, shText s, shAdvance s, fromMaybe (0, 0, 0, 0) (lfInkBox fonts (shFace s) (shGlyph s)))
        | s <- lfShape fonts (Shaping role False [] False) t
        ]
  pure
    MathFont
      { mfFace = face,
        mfConstantRaw = mtConstant table,
        mfUnitsPerEm = upem,
        mfGlyph = glyphOf,
        mfMetrics = metrics,
        mfItalic = em . mtItalics table,
        mfTopAccent = fmap em . mtTopAccent table,
        mfVariants = \v g -> [(x, em a) | (x, a) <- mtVariants table v g],
        mfAssembly = \v g ->
          let (ps, ic) = mtAssembly table v g
           in ([Part (mpGlyph p) (em (mpStart p)) (em (mpEnd p)) (em (mpAdvance p)) (mpExtender p) | p <- ps], em ic),
        mfMinOverlap = em . mtMinOverlap table,
        mfKern = \g corner h -> em (mtKern table g corner (round (h * fromIntegral upem))),
        mfText = textGlyphs
      }

-- | G08801 (root ADR 0640): the font of math has no OpenType @MATH@ table.
mathTableDiagnostics :: FileId -> Style -> LoadedFonts -> [Diagnostic]
mathTableDiagnostics fid style fonts =
  [ diagnostic "G08801" Error (mkSpan fid 0 0) "[fonts.math] のフォントに OpenType MATH テーブルがありません"
  | isJust (lfFontOf fonts 0),
    isNothing (mathFontOf fonts (bodyRole style))
  ]

-- | Slot key carrying an index into 'Unit.uMathBoxes' (root ADR 0761).
mathSlotKey :: Int -> Text
mathSlotKey slot = "\0m\0" <> T.pack (show slot)

-- | Decode a slot key produced by 'mathSlotKey', accepting only non-negative ASCII decimals.
decodeMathSlot :: Text -> Maybe Int
decodeMathSlot t = do
  rest <- T.stripPrefix "\0m\0" t
  if T.null rest || not (T.all (\c -> isAscii c && isDigit c) rest)
    then Nothing
    else case TR.decimal rest of
      Right (n, trailing) | T.null trailing && n >= 0 -> Just n
      _ -> Nothing

-- | Typed payload for one row of a display formula carried through line breaking.
displayMathBox :: Int -> Text -> [MathRow] -> MathBox
displayMathBox i env rows =
  MathBoxDisplay i env (map mathRowCells rows) tex
  where
    tex = T.intercalate " \\\\ " [T.intercalate " & " (map mathExprToTex (mathRowCells r)) | r <- rows]

-- | Typed payload for an empty box as wide as a text in the surrounding role.
phantomMathBox :: Text -> MathBox
phantomMathBox = MathBoxPhantom

-- | Typed payload for a row number box of a display formula.
numberMathBox :: Text -> Text -> MathBox
numberMathBox = MathBoxNumber

{- | For each glyph of the number of a formula, its advance in em when it
stands for a number that is not decided (root ADR 0872).
-}
undecidedGlyphs :: MathFont -> MathBox -> [Maybe Rational]
undecidedGlyphs f = \case
  MathBoxNumber _ n -> go n [(T.length t, a) | (_, _, t, a, _) <- mfText f n]
  _ -> []
  where
    go _ [] = []
    go n ((len, advance) : rest) =
      let (own, after) = T.splitAt len n
       in (if T.any (== undecidedMark) own then Just advance else Nothing) : go after rest

-- | Pieces of an inline math expression for line breaking, in em.
inlineMathPieces :: MathFont -> MathExpr -> [(MathBox, Rational, (Rational, Rational, Rational), Int)]
inlineMathPieces f expr =
  case layoutInlinePieces f (mathExprToNodes expr) of
    [] -> [(MathBoxPiece 0 expr, 0, (0, 0, 0), 10000)]
    ps -> [(MathBoxPiece i expr, bW b, (gapWidth g, gapStretch g, gapShrink g), gapPenalty g) | (i, (b, g)) <- zip [0 ..] ps]

-- | Row index (0-based) and total row count of a display math box.
mathBoxDisplayPosition :: MathBox -> Maybe (Int, Int)
mathBoxDisplayPosition = \case
  MathBoxDisplay i _ rows _ -> Just (i, length rows)
  _ -> Nothing

-- | The @/Alt@ text of a @Formula@ structure element: expanded TeX, empty for non-math display parts.
mathBoxAltText :: MathBox -> Text
mathBoxAltText = \case
  MathBoxNumber {} -> ""
  MathBoxPhantom {} -> ""
  mb -> mathBoxSourceText mb

-- | The @ActualText@ of a math box: expanded TeX on the first piece/row, empty on continuations.
mathBoxSourceText :: MathBox -> Text
mathBoxSourceText = \case
  MathBoxPhantom {} -> ""
  MathBoxNumber _ n -> withQuestionMarks n
  MathBoxPiece i expr -> if i == 0 then mathExprToTex expr else ""
  MathBoxDisplay _ _ _ tex -> tex
  MathBoxPicture {} -> ""

-- | The laid-out box of an inline math piece or display row.
inlineMathBoxOf :: MathFont -> MathBox -> Box
inlineMathBoxOf f = \case
  MathBoxPhantom x -> Box (sum [a | (_, _, _, a, _) <- mfText f x]) 0 0 0 [] Nothing False
  MathBoxNumber w n ->
    let width = sum [a | (_, _, _, a, _) <- mfText f w]
        b = layoutInline f [NText n]
     in b {bW = width, bItems = moved (width - bW b) 0 (bItems b)}
  MathBoxPiece i expr ->
    maybe (layoutInline f []) fst (listToMaybe (drop i (layoutInlinePieces f (mathExprToNodes expr))))
  MathBoxDisplay i env rows _ ->
    let boxes = layoutDisplayCells f env rows
     in fromMaybe (layoutInline f []) (listToMaybe (drop i boxes))
  -- a picture is drawn from its own drawing (root ADR 0786)
  MathBoxPicture _ w h d -> Box w h d 0 [] Nothing False

layoutDisplayCells :: MathFont -> Text -> [[MathExpr]] -> [Box]
layoutDisplayCells f env rows = case rows of
  [cell] | [single] <- cell -> [layoutDisplay f (mathExprToNodes single)]
  _ | env == "gather" || env == "gather*" -> [layoutDisplay f (concatMap mathExprToNodes cell) | cell <- rows]
  _ -> layoutRows f (map (map mathExprToNodes) rows)

-- | Width, height, and depth of a box in em.
mathMetricsEm :: Box -> (Rational, Rational, Rational)
mathMetricsEm b = (bW b, bH b, bD b)
