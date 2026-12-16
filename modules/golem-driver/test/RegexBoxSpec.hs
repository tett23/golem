{- | The boxes of regex styles in the vertical PDF (root ADR 0661): a run
of symbols set in a box of one character, the text of the PDF as the
source has it, and regex-matches-v1 over the same evaluation.
-}
module RegexBoxSpec (regexBoxTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Driver.RegexMatches
import Golem.Layout.Japanese (BoxKind (..), boxKind)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Length (Sp (..))
import Golem.Project (ProjectFailure (..))
import Golem.Syntax (Profile (..), isError)
import Golem.Syntax.Sha256 (sha256)
import Golem.Typeset (PdfLayout (..), SetLine (..))
import PdfSpec (fontResources, toUnicodeEntries)
import SpecimenGeometrySpec (jaLatin, layoutAndFontsOf)
import Support
import System.Directory (copyFile, createDirectoryIfMissing)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

regexBoxTests :: TestTree
regexBoxTests =
  testGroup
    "the boxes of regex styles (root ADR 0661)"
    [ testCase "root_adr0710_i4_ligature: !?, two dashes and two long vowel marks each in a box of one character, extracted as written" $
        withBoxProject $ \dir -> do
          (_, pl, _) <- layoutAndFontsOf dir
          let boxes = [(boxKind c, bcText c, w) | sl <- Map.elems (plLines pl), Box w c <- lineItems (slLine sl), not (T.null (bcText c))]
              em = [w | (_, "あ", w) <- boxes]
          -- one character along the line each, the tate-chu-yoko and the run of dashes
          [(k, w) | (k, t, w) <- boxes, t `elem` ["!?", "――", "ーー"]] @?= [(KindTcy, w) | w <- take 1 em] <> [(KindFit, w) | w <- take 1 em] <> [(KindFit, w) | w <- take 1 em]
          -- ISBN in two characters, kana and digits in 1.5
          [(k, w) | (k, t, w) <- boxes, t `elem` ["ISBN", "かな12"]] @?= [(KindFit, 2 * w) | w <- take 1 em] <> [(KindFit, Sp (round (toRational (unSp w) * 3 / 2))) | w <- take 1 em]
          pdf <- pdfOf dir
          content <- BS.concat <$> inflateAll pdf
          resources <- fontResources pdf
          let cmaps = Map.fromList [(name, toUnicodeEntries [cmap]) | (name, _, cmap) <- resources]
              drawn = drawnGlyphs content
              text = T.concat (mapMaybe (\g -> Map.lookup (dFont g) cmaps >>= Map.lookup (dGlyph g)) drawn)
          -- the text of the PDF in the order of the source
          assertBool ("the text of the PDF: " <> T.unpack text) ("あ!?い――うーー。ISBN、かな12。" `T.isInfixOf` text)
          let glyphsOf t = [map readDouble (dMatrix g) | g <- drawn, (Map.lookup (dFont g) cmaps >>= Map.lookup (dGlyph g)) == Just t]
          -- the two dashes the font sets as one glyph of two ems: squeezed down the line to one
          glyphsOf "――" @?= [[1, 0, 0, 0.5]]
          -- the two marks, 0.05 em closer between them, squeezed down the line to 1 / 1.95 of them
          glyphsOf "ー" @?= replicate 2 [1, 0, 0, 0.512],
      testCase "root_adr0710_i2_matches: regex-matches-v1 gives the SHA-256 of the inputs, the matches and their bytes" $
        withBoxProject $ \dir -> do
          source <- BS.readFile (dir </> "a.gm")
          style <- BS.readFile (dir </> "style.toml")
          e <- evaluateProject Prod dir >>= either (assertFailure . show . pfDiagnostics) pure
          let inputs = [("manuscript:a.gm", source), ("settings:style.toml", style)]
              m = regexMatchesV1 inputs e
          rmInputSha256 m @?= inputsSha256 inputs
          filter isError (rmDiagnostics m) @?= []
          rmCandidates m
            @?= [ MatchCandidate 0 "a.gm#0" [MatchSpan "a.gm" 3 5] True True (Just 1) "boxed" Nothing,
                  MatchCandidate 1 "a.gm#0" [MatchSpan "a.gm" 8 14] True True (Just 1) "boxed" Nothing,
                  MatchCandidate 1 "a.gm#0" [MatchSpan "a.gm" 17 23] True True (Just 1) "boxed" Nothing,
                  MatchCandidate 2 "a.gm#0" [MatchSpan "a.gm" 26 30] True True (Just 2) "boxed" Nothing,
                  MatchCandidate 3 "a.gm#0" [MatchSpan "a.gm" 33 41] True True (Just (3 / 2)) "boxed" Nothing
                ]
          -- the length of each name as 64 bits, big-endian, the name and the SHA-256 of the content
          inputsSha256 [("a", "x")] @?= hex (sha256 (BS.pack [0, 0, 0, 0, 0, 0, 0, 1] <> "a" <> sha256 "x"))
          -- two manuscripts with three matching paragraphs get gapless per-manuscript IDs
          withSystemTempDirectory "golem-regex-matches-ids" $ \tmp2 -> do
            BS.writeFile (tmp2 </> "manifest.toml") (TE.encodeUtf8 (T.replace "chapters = [\"a.gm\"]" "chapters = [\"a.gm\", \"b.gm\"]" (TE.decodeUtf8 miniManifest)))
            BS.writeFile (tmp2 </> "style.toml") (pdfStyle <> "\n[character-styles.bang]\nbox = \"tcy\"\n\n[paragraph-styles.body]\nregex-styles = [{ pattern = \"[!?]+\", style = \"bang\" }]\n")
            BS.writeFile (tmp2 </> "a.gm") (TE.encodeUtf8 "あ!い\n\nう?え\n")
            BS.writeFile (tmp2 </> "b.gm") (TE.encodeUtf8 "お!か\n")
            e2 <- evaluateProject Prod tmp2 >>= either (assertFailure . show . pfDiagnostics) pure
            map mcParagraph (rmCandidates (regexMatchesV1 [] e2)) @?= ["a.gm#0", "a.gm#1", "b.gm#0"]
    ]
  where
    readDouble :: BS.ByteString -> Double
    readDouble b = read (BC.unpack (if "." `BS.isPrefixOf` b then "0" <> b else b))
    hex = TE.decodeUtf8 . BL.toStrict . B.toLazyByteString . B.byteStringHex

-- | A one-chapter vertical project with the fonts of the specimens, a tate-chu-yoko and a fit box of regex styles.
withBoxProject :: (FilePath -> IO a) -> IO a
withBoxProject act = withSystemTempDirectory "golem-regex-box" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") miniManifest
  BS.writeFile (tmp </> "style.toml") (pdfStyle <> "\n[fonts.body]\nja = \"fonts/ja.otf\"\nlatin = \"fonts/latin.otf\"\n" <> boxes)
  BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 "あ!?い――うーー。ISBN、かな12。\n")
  createDirectoryIfMissing True (tmp </> "fonts")
  forM_ jaLatin $ \(to, from) -> copyFile from (tmp </> "fonts" </> to)
  act tmp
  where
    boxes =
      TE.encodeUtf8
        "\n[character-styles.bang]\nbox = \"tcy\"\n\n[character-styles.latin]\nsynthetic-bold = false\n\n[character-styles.mixed]\nsynthetic-bold = false\n\n[character-styles.dash]\nbox = \"fit\"\ninner-tracking = -50\n\n[paragraph-styles.body]\nregex-styles = [{ pattern = \"[!！][?？]\", style = \"bang\" }, { pattern = \"[―—ー]{2}\", style = \"dash\" }, { pattern = \"[A-Z]+\", style = \"latin\", box = \"fit\", box-width = 2 }, { pattern = \"[ぁ-ん]+[0-9]+\", style = \"mixed\", box = \"fit\", box-width = 1.5 }]\n"

-- | The PDF of a project, with the real fonts.
pdfOf :: FilePath -> IO BS.ByteString
pdfOf dir = do
  r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optFonts = realProvider}
  assertEqual "no errors" [] [d | d <- brDiagnostics r, isError d]
  case filter (".pdf" `T.isSuffixOf`) (map T.pack (brWritten r)) of
    [p] -> BS.readFile (T.unpack p)
    other -> assertFailure (show other)
