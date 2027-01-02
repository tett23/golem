{- | The type of a picture of TikZ set as the body is (root ADR 0805): its
character styles, and the lines of a node of @text width@.
-}
module Golem.Typeset.TikzText
  ( TypeGlyph (..),
    styledRun,
    typeLook,
    typeGlyphs,
    textLines,
  )
where

import Data.ByteString qualified as BS
import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble (linePictureSize)
import Golem.Doc.IR (Inline, InlineF (..))
import Golem.Layout.Align qualified as A
import Golem.Layout.Hyphenation.Languages (exceptionPatterns)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass hiding (Sp)
import Golem.Layout.Look
import Golem.LayoutSpec (PageGeometry (..))
import Golem.Length (Sp (..), Unit (Pt), fromSp, zwToSp)
import Golem.Math.Layout qualified as ML
import Golem.Math.Syntax (nodesToMathExpr, parseMathWithDiags, parseStyleMacros)
import Golem.Project.Style.Local (LocalStyles (..))
import Golem.Project.Style.Types (Composition (..), Style (..))
import Golem.Syntax (FileId (..), SrcSpan (..), mkSpan)
import Golem.Tikz (TextLine (..))
import Golem.Tikz.IR (LabelPart (..), LabelRun (..))
import Golem.Typeset.Flow.Input (withMath)
import Golem.Typeset.Flow.Types (adjustedParams, bodyLook, composeEnv, emptyAssumed, kpParams)
import Golem.Typeset.Fonts
import Golem.Typeset.Math (inlineMathBoxOf, mathFontOf)

{- | A glyph of a text from the start of the text on its baseline: its face,
its code in the face, its text, where it is, its size, how much it is
drawn out along the line, its slant, and the stroke of synthetic bold.
-}
data TypeGlyph = TypeGlyph
  { tgFace :: !Int,
    tgGlyph :: !Int,
    tgText :: !Text,
    tgAt :: !(Sp, Sp),
    tgSize :: !Sp,
    tgStretch :: !Rational,
    tgSlant :: !Rational,
    tgStroke :: !Sp
  }
  deriving stock (Eq, Show)

{- | Whether a run is set in a look of the body: one of a line of @text
width@, or one with a character style. The others are set as one string in
the font of the body, as before root ADR 0805.
-}
styledRun :: LabelRun -> Bool
styledRun run = isJust (lrX run) || not (null (lrStyle run))

-- | The look of the body at a size, inside character styles, the outermost first.
typeLook :: Style -> Sp -> [Text] -> Look
typeLook style size = foldl' (\look name -> restyle style look (CharStyle (mkSpan (FileId 0) 0 0) name [])) (bodyLook style size)

{- | The width of a horizontal text in a look and its glyphs, as the body
draws them: the roles of its sides, their features, the tracking, the
baseline shift, synthetic bold and slant, and a run of dashes as one line.
-}
typeGlyphs :: LoadedFonts -> Look -> Text -> (Sp, [TypeGlyph])
typeGlyphs fonts look txt
  | T.length txt > 1,
    T.all (`elem` joinedDashes) txt,
    Just dashes <- traverse dash (zip [0 ..] (T.unpack txt)) =
      (size * fromIntegral (T.length txt), dashes)
  | otherwise = (last starts, zipWith ($) (map snd placed) starts)
  where
    size = lkSize look
    em = zwToSp size
    glyph synthetic stroke stretch g x =
      TypeGlyph
        { tgFace = shFace g,
          tgGlyph = shGlyph g,
          tgText = shText g,
          tgAt = (x + em (fst (shOffset g)), lkBaselineShift look + em (snd (shOffset g))),
          tgSize = zwToSp size (shScale g),
          tgStretch = stretch,
          tgSlant = if synSlant synthetic then syntheticSlant else 0,
          tgStroke = if synBold synthetic then syntheticStroke stroke size else 0
        }
    placed =
      [ (em (shAdvance g) + after, glyph (syntheticOf look latin) (if latin then syntheticStrokeLatin else syntheticStrokeJa) 1 g)
      | (role, r, latin) <- runsOf fonts look txt,
        let shaped = lfShape fonts ((shapingForFonts fonts False look (T.head r)) {shRole = role, shVertical = False}) r,
        (g, (after, _)) <- zip shaped (trackingAfter (lookTracking look) (T.length r) shaped)
      ]
    starts = scanl (+) 0 (map fst placed)
    -- the ink of each dash fills its em (docs/adr/0172)
    dash (k, c) = case dashShaped fonts False look c of
      [g] | Just (from, to) <- dashInk fonts False g -> let s = 1 / (to - from) in Just (glyph (lkSynthetic look) syntheticStrokeJa s g (size * fromInteger k - em (s * from)))
      _ -> Nothing

{- | The content of a node broken into lines of a width, in points, as a
paragraph of the body without indents: with its composition, its
adjustment of the lines, and the hyphenation of the file. A formula breaks
where one in a line of the body does.
-}
textLines :: PdfInput -> PageGeometry -> LoadedFonts -> FileId -> Double -> Text -> [LabelRun] -> [TextLine]
textLines inp pageGeom fonts fid width align runs = map lineOf (brLines (A.breakAligned paragraph params (const measure) items))
  where
    style = docStyle inp fid
    -- a node is set horizontally in a vertical book too
    geom = pageGeom {pgVertical = False}
    measure = Sp (round (toRational width * 65536))
    paragraph
      | "justify" `elem` T.words align = A.Justified (Just A.LineStart)
      | "right" `elem` T.words align = A.Ragged A.LineEnd
      | "center" `elem` T.words align = A.Ragged A.LineCenter
      | otherwise = A.Ragged A.LineStart
    ragged = case paragraph of
      A.Ragged _ -> True
      _ -> False
    -- the glyphs of a picture are not expanded
    params = (adjustedParams style Nothing (kpParams style geom)) {pExpansion = Nothing}
    sized scale
      | scale == 1 = pgFontSize geom
      | otherwise = Sp (round (toRational (unSp (pgFontSize geom)) * toRational scale))
    composed = composeEnv (bookLanguage inp) style geom fonts emptyAssumed (bodyLook style (sized (maybe 1 lrScale (listToMaybe runs))))
    env =
      withMath
        (linePictureSize (piBook inp))
        fonts
        IntMap.empty
        composed
          { cePatterns = exceptionPatterns (bookLanguage inp) (maybe Map.empty lsHyphenationExceptions (Map.lookup fid (piLocalStyles inp))) (compHyphenationExceptions (stComposition (piStyle inp))),
            ceRestyle = \look inline -> case inline of
              CharStyle _ name _ | Just run <- Map.lookup name sizes -> bodyLook style (sized (lrScale run))
              _ -> ceRestyle composed look inline
          }
    items = fst (composeInlines env (zipWith inlineOf [0 ..] runs))
    -- the size of a run is the look of a style of its own name around it
    sizes = Map.fromList (zip (map sizeName [0 ..]) runs)
    sizeName ix = "\0tikz-size\0" <> T.pack (show (ix :: Int))
    macros = fst (parseStyleMacros (stMathMacros style))
    mathFont = mathFontOf fonts (bodyRole style)
    inlineOf :: Int -> LabelRun -> Inline
    inlineOf ix run = CharStyle at (sizeName ix) [foldr (\name inner -> CharStyle at name [inner]) content (lrStyle run)]
      where
        -- the file of the span is the number of the run, which the boxes keep
        at = mkSpan (FileId ix) 0 (BS.length (TE.encodeUtf8 (partText (lrPart run))))
        content = case lrPart run of
          Literal t -> Text at t
          part
            | isNothing mathFont -> Text at (partText part)
            | otherwise -> MathInline at (partText part) (nodesToMathExpr (fst (parseMathWithDiags macros (partText part))))
    numbered = Map.fromList (zip [0 ..] runs)
    runOf c = let FileId ix = spanFile (snd (bcSource c)) in Map.lookup ix numbered
    lineOf l =
      TextLine
        { txWidth = points (lineTarget l + lineOverflow l - (if ragged then A.lineSlack l else 0)),
          txHeight = maximum (0 : [h | (h, _, _, _) <- parts]),
          txDepth = maximum (0 : [d | (_, d, _, _) <- parts]),
          txTop = maximum (0 : [top | (_, _, top, _) <- parts]),
          txRuns = [run | (_, _, _, run) <- parts]
        }
      where
        placed = placeLine l
        lastIx = length placed - 1
        parts = concat (zipWith part [0 ..] placed)
        before i = listToMaybe [(run, bcLook c) | (Box _ c, _) <- reverse (take i placed), Just run <- [runOf c]]
        typed look x run t =
          ( points (zwToSp (lkSize look) (3 / 4)),
            points (zwToSp (lkSize look) (1 / 4)),
            0.88 * points (lkSize look),
            run {lrX = Just (points x), lrStyle = styleOf run, lrPart = Literal t}
          )
        styleOf run = case lrPart run of
          Literal _ -> lrStyle run
          _ -> []
        part i (item, off) = case item of
          Box _ c
            | Just run <- runOf c,
              Just mb@(MathBoxPiece k _) <- bcMath c,
              Just mf <- mathFont ->
                let box = inlineMathBoxOf mf mb
                    em = zwToSp (lkSize (bcLook c))
                    h = points (em (ML.bH box))
                 in [(h, points (em (ML.bD box)), h, run {lrX = Just (points off), lrStyle = [], lrPart = FormulaPiece k (partText (lrPart run))})]
            | Just run <- runOf c,
              not (T.null (bcText c)) ->
                let pre = case T.unpack (bcText c) of
                      [ch] | boxKind c == KindPunctuation -> punctuationPre fonts False (bcLook c) ch
                      _ -> 0
                 in [typed (bcLook c) (off + bcPadStart c - pre) run (bcText c)]
          -- a space between words is a character of the text of the page
          Glue {itemKind = WordSpaceGlue} | Just (run, look) <- before i -> [typed look off run " "]
          Penalty w _ hyphen | endsWithHyphen hyphen, i == lastIx, w > 0, Just (run, look) <- before i -> [typed look off run "-"]
          _ -> []
    points = realToFrac . fromSp Pt :: Sp -> Double

partText :: LabelPart -> Text
partText = \case
  Literal t -> t
  Formula t -> t
  FormulaPiece _ t -> t
