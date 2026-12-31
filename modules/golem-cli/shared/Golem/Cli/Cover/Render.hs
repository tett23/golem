-- | Serialize a one-page cover and its finishing instructions (root ADR 0697).
module Golem.Cli.Cover.Render (renderCover, sha256Hex) where

import Control.Monad (unless)
import Data.Aeson (Value (..), eitherDecodeStrict', object, (.=))
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Cli.Cover.Config (CoverPlan (..), MmRect (..), paperJson, pdfRect, spineJson)
import Golem.Length qualified as Length
import Golem.Pdf qualified as Pdf
import Golem.Pdf.Rect (Rect (..))
import Golem.Project.Die (dieInstructions, dieJson, dieLineWeight, dieLines)
import Text.Printf (printf)

-- | The PDF of the cover, the PDF of the lines of its die when it has some (root ADR 0843), and finishing.json.
renderCover :: CoverPlan -> Maybe ByteString -> Either Text (ByteString, Maybe ByteString, Value)
renderCover plan input = do
  artwork <- traverse (importArtwork media) input
  trimBox <- jsonBox trim
  bleedBox <- jsonBox bleed
  panelBoxes <- traverse panelJson panels
  let page = Pdf.Page media trim bleed [Pdf.Artifact Pdf.Layout (marks artwork)] []
      instanceId = Pdf.instanceId [TE.encodeUtf8 (planKind plan), BC.pack (show page), maybe BS.empty Pdf.ipFile artwork]
      bytes = written page (maybe Map.empty (Map.singleton artworkRef . Pdf.ImportedForm) artwork) instanceId
      diePage = case planDie plan of
        Just die | lines'@(_ : _) <- dieLines die -> Just (Pdf.Page media trim bleed [Pdf.Artifact Pdf.Layout [Pdf.SetColor (Pdf.Swatch 0 0 0 100), Pdf.StrokedPath (Pdf.LineStroke (Pdf.solidStroke dieLineWeight) [] 0) (Pdf.Path lines')]] [])
        _ -> Nothing
      dieBytes = (\p -> written p Map.empty (Pdf.instanceId [TE.encodeUtf8 (planKind plan), "die", BC.pack (show p)])) <$> diePage
      written sheet forms instanceOf =
        Pdf.writePdfWith
          id
          Pdf.Document
            { Pdf.docPages = [sheet],
              Pdf.docFonts = Map.empty,
              Pdf.docImages = Map.empty,
              Pdf.docForms = forms,
              Pdf.docTitle = planKind plan,
              Pdf.docDate = (1970, 1, 1),
              Pdf.docId = Pdf.documentId ("urn:golem:cover:" <> hex instanceOf),
              Pdf.docInstanceId = instanceOf,
              Pdf.docProducer = "Golem",
              Pdf.docPdfX = Nothing,
              Pdf.docLang = "ja",
              Pdf.docPdfUa = Nothing,
              Pdf.docStructure = Pdf.structElem Pdf.SDocument [],
              Pdf.docPageLabels = [],
              Pdf.docOutline = [],
              Pdf.docScreen = False
            }
      finishing =
        object $
          [ "version" .= (if second then 2 else 1 :: Int),
            "pdfSha256" .= sha256Hex bytes,
            "page" .= (1 :: Int),
            "kind" .= planKind plan,
            "trimBox" .= trimBox,
            "bleedBox" .= bleedBox,
            "panels" .= panelBoxes,
            "paper" .= object ["body" .= paperJson (planBodyPaper plan), "output" .= paperJson (planOutputPaper plan)],
            "spine" .= spineJson plan,
            "finish" .= planFinish plan,
            "template" .= isNothing artwork
          ]
            <> concat [["binding" .= planBinding plan, "die" .= (dieJson . dieInstructions (0, 0) Nothing ((\pdf -> ("die.pdf", sha256Hex pdf)) <$> dieBytes) <$> planDie plan)] | second]
  pure (bytes, dieBytes, finishing)
  where
    -- version 1 has no word for a spine read from production.json (root ADR 0842) and none for a die
    second = isJust (planProduction plan) || isJust (planDie plan)
    fromTopLeft = pdfRect (heightMm (planMedia plan))
    media = fromTopLeft (planMedia plan)
    trim = fromTopLeft (planTrim plan)
    bleed = fromTopLeft (planBleed plan)
    panels = [(kind, fromTopLeft rect) | (kind, rect) <- planPanels plan]
    marks Nothing = templateMarks trim (map snd panels)
    marks (Just page) =
      let (width, height) = Pdf.ipSize page
          artRect = Rect 0 0 (Length.toSp Length.Pt width) (Length.toSp Length.Pt height)
       in [Pdf.ClippedPath (Pdf.Path [rectangleOutline bleed]) [Pdf.Form artworkRef artRect]]

artworkRef :: Pdf.FormRef
artworkRef = Pdf.FormRef 1

{- | The importer already applies the input box origin and page rotation.
Its normalisation maps the remaining artwork to the unit square.
-}
importArtwork :: Rect -> ByteString -> Either Text Pdf.ImportedPage
importArtwork (Rect _ _ width height) input = do
  page <- first Pdf.importErrorText (Pdf.importPage 1 input)
  case Pdf.importPage 2 input of
    Left (Pdf.NoSuchPage 2 1) -> pure ()
    _ -> Left "絵柄の PDF は 1 ページにしてください"
  let (artWidth, artHeight) = Pdf.ipSize page
      -- Allow the precision of page coordinates serialized by the writer.
      matches dimension sp = abs (dimension - Length.fromSp Length.Pt sp) <= 1 % 10000
  unless (matches artWidth width && matches artHeight height) (Left "絵柄の PDF の寸法を出力用紙と同じにしてください")
  pure page

-- | Round the finishing coordinates with the exact formatter used by the PDF writer.
jsonBox :: Rect -> Either Text Value
jsonBox (Rect x y w h)
  | Pdf.spToPt x == Pdf.spToPt (x + w) || Pdf.spToPt y == Pdf.spToPt (y + h) =
      Left "矩形の幅と高さは PDF で表せる正の長さにしてください"
  | otherwise =
      first T.pack . eitherDecodeStrict' . TE.encodeUtf8 $
        "[" <> T.intercalate "," (map Pdf.spToPt [x, y, x + w, y + h]) <> "]"

panelJson :: (Text, Rect) -> Either Text Value
panelJson (kind, rect) = do
  box <- jsonBox rect
  pure (object ["kind" .= panelName kind, "box" .= box])
  where
    panelName "front-flap" = "frontFlap"
    panelName "back-flap" = "backFlap"
    panelName name = name

templateMarks :: Rect -> [Rect] -> [Pdf.Mark]
templateMarks trim@(Rect x y w h) panels =
  let right = x + w
      top = y + h
      boundaries = [Pdf.SubPath (edge, y) [Pdf.LineTo (edge, top)] False | edge <- nub [u | Rect u _ _ _ <- panels], x < edge, edge < right]
      stroke = Pdf.LineStroke (Pdf.solidStroke (Length.toSp Length.Pt (1 % 2))) [] 0
   in [Pdf.SetColor (Pdf.Swatch 0 0 0 70), Pdf.StrokedPath stroke (Pdf.Path (rectangleOutline trim : boundaries))]

rectangleOutline :: Rect -> Pdf.SubPath
rectangleOutline (Rect x y w h) =
  Pdf.SubPath (x, y) (map Pdf.LineTo [(x + w, y), (x + w, y + h), (x, y + h)]) True

hex :: ByteString -> Text
hex = T.pack . concatMap (printf "%02x") . BS.unpack

sha256Hex :: ByteString -> Text
sha256Hex = hex . Pdf.sha256
