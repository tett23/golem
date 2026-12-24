-- | The fold marks of a build, the folds of layout-map.json and G07173 (root ADR 0797).
module FoldMarksSpec (foldMarksTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (find, isSuffixOf)
import Data.Maybe (isJust)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Project (pdfOutputName)
import Golem.Syntax
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | A sheet with a bleed of 3 mm, of the size and with the other keys of [page].
sheetStyle :: BS.ByteString -> BS.ByteString -> BS.ByteString
sheetStyle size keys =
  "[page]\nsize = "
    <> size
    <> "\nlayout = \"single\"\nbleed = \"3mm\"\n"
    <> keys
    <> "\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 10\nlines = 4\nline-pitch = \"15pt\"\nposition = { top = \"5mm\", left = \"5mm\" }\n"

jacket, wide, flyer :: BS.ByteString
jacket = "{ panels = [\"80mm\", \"127mm\", \"19mm\", \"127mm\", \"80mm\"], height = \"188mm\" }"
wide = "{ width = \"433mm\", height = \"188mm\" }"
flyer = "{ width = \"210mm\", height = \"100mm\" }"

-- | The number of the lines, one paragraph each: four go on a page.
linesOf :: Int -> T.Text
linesOf n = T.replicate n "本文。\n\n"

data Out = Out
  { outWarnings :: [(T.Text, Diagnostic)],
    outErrors :: [Diagnostic],
    outPdf :: Maybe BS.ByteString,
    outFolds :: [T.Text]
  }

{- | A build of the style and the source: G07173 with the line of style.toml
each is on, the errors, the PDF and the folds of the pages of
layout-map.json.
-}
buildOf :: Profile -> CropMarks -> BS.ByteString -> T.Text -> IO Out
buildOf profile marks style source = withSystemTempDirectory "golem-folds" $ \tmp -> do
  writeProject tmp miniManifest style source []
  r <- build (defaultOptions tmp) {optProfile = profile, optTargets = Just [TargetPdf], optFonts = fakeProvider, optMarks = marks, optSourceMap = True}
  pdf <- traverse BS.readFile (find (".pdf" `isSuffixOf`) (brWritten r))
  json <- maybe (pure "") (const (TE.decodeUtf8 <$> BS.readFile (tmp </> "build/pdf/layout-map.json"))) pdf
  text <- TE.decodeUtf8 <$> BS.readFile (tmp </> "style.toml")
  let at d = T.drop (spanStart (diagSpan d)) text
      folds = [T.takeWhile (/= '}') f | f <- drop 1 (T.splitOn "\"folds\":{" json)]
  pure (Out [(at d, d) | d <- brDiagnostics r, diagCode d == DiagnosticCode "G07173"] (filter isError (brDiagnostics r)) pdf folds)

-- | A PDF without the instance ID of its trailer and of its XMP.
withoutInstance :: BS.ByteString -> BS.ByteString
withoutInstance = cut "InstanceID>" "<" . cut "/ID [<" "]"
  where
    cut from to b = case BS.breakSubstring from b of
      (before, rest)
        | BS.null rest -> before
        | otherwise -> before <> from <> cut from to (snd (BS.breakSubstring to (BS.drop (BS.length from) rest)))

-- | Millimetres from the lower left corner of the trimmed page in the user space of the PDF, in sp.
inMap :: Rational -> [Rational] -> T.Text
inMap origin ps = T.intercalate "," [T.pack (show (toSp origin + toSp p)) | p <- ps]
  where
    toSp x = round (x * 72 * 65536 / (254 / 10)) :: Integer

foldMarksTests :: [TestTree]
foldMarksTests =
  [ testCase "root ADR 0797 I10: what may spoil the print is a warning at its value, in dev and in prod, and the PDF is written"
      $ forM_
        [ -- size, the keys, the lines of the source, the marks, the texts the warnings are at
          ("a fold on a panel edge twice", jacket, "folds = [\"panels\", \"80mm\"]\n", 1, JapaneseMarks, ["\"80mm\"]"]),
          ("the left edge of the page", wide, "folds = [\"0mm\"]\n", 1, WesternMarks, ["\"0mm\"", "\"0mm\""]),
          ("the right edge of the page", wide, "folds = [\"433mm\"]\n", 1, WesternMarks, ["\"433mm\"", "\"433mm\""]),
          ("a fold out of the MediaBox", wide, "folds = [\"-20mm\", \"80mm\"]\n", 1, JapaneseMarks, ["\"-20mm\""]),
          ("panels of a size without them", wide, "folds = [\"panels\", \"80mm\"]\n", 1, JapaneseMarks, ["\"panels\""]),
          ("a sheet folded in two over its centre marks", flyer, "folds = [\"105mm\"]\n", 1, JapaneseMarks, []),
          ("two panels of one width", "{ panels = [\"105mm\", \"105mm\"], height = \"100mm\" }", "", 1, JapaneseMarks, []),
          ("a line on the line along the edge of a centre mark", flyer, "folds = [\"106mm\"]\nfold-marks = { length = \"6mm\" }\n", 1, JapaneseMarks, ["{ length"]),
          ("the same fold with the usual length", flyer, "folds = [\"106mm\"]\n", 1, JapaneseMarks, []),
          ("a panel edge without a fold", jacket, "folds = [\"80mm\", \"206mm\", \"226mm\", \"353mm\"]\n", 1, JapaneseMarks, ["\"206mm\""]),
          ("panel edges without a fold on the even pages, once each", "{ panels = [\"70mm\", \"70mm\", \"70mm\"], height = \"100mm\" }", "folds = [{ x = \"70mm\", pages = \"odd\" }, { x = \"140mm\", pages = \"odd\" }]\n", 20, JapaneseMarks, ["[{ x", "[{ x"]),
          ("the same folds in a book of one page", "{ panels = [\"70mm\", \"70mm\", \"70mm\"], height = \"100mm\" }", "folds = [{ x = \"70mm\", pages = \"odd\" }, { x = \"140mm\", pages = \"odd\" }]\n", 1, JapaneseMarks, []),
          ("no fold of a jacket", jacket, "folds = []\n", 1, JapaneseMarks, []),
          ("fold-marks without panels and folds", wide, "fold-marks = \"dashed\"\n", 1, JapaneseMarks, ["\"dashed\""]),
          ("folds near each other on different pages", flyer, "folds = [{ x = \"80mm\", pages = \"odd\" }, { x = \"80.5mm\", pages = \"even\" }]\n", 20, JapaneseMarks, []),
          ("folds of 1 mm", flyer, "folds = [\"80mm\", \"81mm\"]\n", 1, JapaneseMarks, []),
          ("folds of the even pages of a book of one page", flyer, "folds = [{ x = \"80mm\", pages = \"even\" }]\n", 1, JapaneseMarks, []),
          ("the jacket", jacket, "", 1, JapaneseMarks, []),
          ("its folds by hand", wide, "folds = [\"80mm\", \"207mm\", \"226mm\", \"353mm\"]\n", 1, JapaneseMarks, []),
          ("no lines", jacket, "folds = [\"80mm\"]\nfold-marks = \"none\"\n", 1, JapaneseMarks, []),
          ("no crop marks", wide, "folds = [\"-20mm\", \"80mm\"]\n", 1, NoMarks, [])
        ]
      $ \(name, size, keys, n, marks, want) ->
        forM_ [Dev, Prod] $ \profile -> do
          out <- buildOf profile marks (sheetStyle size keys) (linesOf n)
          let got = outWarnings out
              message = name <> show (profile, map (diagMessage . snd) got)
          assertBool message (length got == length want && and [w `T.isPrefixOf` at | (w, (at, _)) <- zip want got])
          assertBool message (all ((== Warning) . diagSeverity . snd) got)
          map diagMessage (outErrors out) @?= []
          assertBool message (isJust (outPdf out)),
    testCase "root ADR 0797 A6, A10: the warnings name the places" $ do
      out <- buildOf Prod JapaneseMarks (sheetStyle jacket "folds = [\"80mm\", \"206mm\", \"226mm\", \"353mm\"]\n") (linesOf 1)
      map (diagMessage . snd) (outWarnings out) @?= ["パネルの境（左端から 207.00mm）に折りがありません。一番近い左端から 206.00mm の折りと 1.00mm ずれています"]
      twice <- buildOf Prod JapaneseMarks (sheetStyle jacket "folds = [\"panels\", \"80mm\"]\n") (linesOf 1)
      map (diagMessage . snd) (outWarnings twice) @?= ["二つの折りが 1mm より近くにあります: 左端から 80.00mm の折りと左端から 80.00mm の折り"],
    testCase "root ADR 0797 I5: the folds of layout-map.json are from the TrimBox, whatever the marks" $ do
      -- the example of the ADR
      example <- buildOf Dev NoMarks (sheetStyle wide "folds = [\"80mm\"]\n") (linesOf 1)
      outFolds example @?= ["\"x\":[15419021],\"y\":[]"]
      let folded keys = "\"x\":[" <> keys <> "],\"y\":[]"
      marked <- buildOf Dev JapaneseMarks (sheetStyle wide "folds = [\"80mm\"]\nfold-marks = \"none\"\n") (linesOf 1)
      outFolds marked @?= ["\"x\":[" <> T.pack (show (14861708 + 557314 + 2415027 :: Integer)) <> "],\"y\":[]"]
      outside <- buildOf Dev NoMarks (sheetStyle flyer "folds = [{ y = \"30mm\" }, \"-20mm\"]\n") (linesOf 1)
      outFolds outside @?= ["\"x\":[" <> inMap 3 [-20] <> "],\"y\":[" <> T.pack (show (557314 + 18577134 - 5573140 :: Integer)) <> "]"]
      parity <- buildOf Dev NoMarks (sheetStyle flyer "folds = [{ x = \"80mm\", pages = \"odd\" }]\n") (linesOf 20)
      take 2 (outFolds parity) @?= [folded "15419021", folded ""]
      forM_ [(jacket, "folds = []\n"), ("{ panels = [\"210mm\"], height = \"100mm\" }", "")] $ \(size, keys) -> do
        none <- buildOf Dev NoMarks (sheetStyle size keys) (linesOf 1)
        outFolds none @?= [folded ""],
    testCase "root ADR 0797 I6: without panels and folds layout-map.json has no folds" $ do
      out <- buildOf Dev JapaneseMarks (sheetStyle wide "") (linesOf 1)
      outFolds out @?= [],
    testCase "root ADR 0797 I7: without crop marks the PDF is the same with every fold-marks, but for its instance ID" $ do
      pdfs <- sequence [outPdf <$> buildOf Prod NoMarks (sheetStyle jacket ("fold-marks = \"" <> line <> "\"\n")) (linesOf 1) | line <- ["solid", "dashed", "none"]]
      case map (fmap withoutInstance) pdfs of
        a : rest -> assertBool "the same" (all (== a) rest && isJust a)
        [] -> assertFailure "no PDF",
    testCase "root ADR 0797 A4: the marks change with the line, and with none they are those of the sheet without folds" $ do
      let pdf keys size = maybe (assertFailure "no PDF") (pure . withoutInstance) . outPdf =<< buildOf Prod JapaneseMarks (sheetStyle size keys) (linesOf 1)
      solid <- pdf "" jacket
      dashed <- pdf "fold-marks = \"dashed\"\n" jacket
      none <- pdf "fold-marks = \"none\"\n" jacket
      unfolded <- pdf "folds = []\n" jacket
      assertBool "solid and dashed" (solid /= dashed)
      assertBool "solid and none" (solid /= none)
      none @?= unfolded,
    testCase "root ADR 0797 I10: a named PDF for print warns under its name, one for the screen does not" $
      withSystemTempDirectory "golem-folds" $ \tmp -> do
        writeProject tmp (miniManifest <> "[pdf-outputs.press]\nfrom = \"pdf\"\n\n[pdf-outputs.reader]\nfrom = \"pdf-screen\"\n") (sheetStyle wide "folds = [\"-20mm\"]\n") (linesOf 1) []
        let named = [TargetNamedPdf n | Just n <- map pdfOutputName ["press", "reader"]]
        r <- build (defaultOptions tmp) {optProfile = Prod, optTargets = Just (TargetPdfScreen : named), optFonts = fakeProvider, optMarks = JapaneseMarks}
        map diagMessage (filter isError (brDiagnostics r)) @?= []
        [lookup "target" (diagFacts d) | d <- brDiagnostics r, diagCode d == DiagnosticCode "G07173"] @?= [Just (FactText "pdf:press")]
        length (filter (".pdf" `isSuffixOf`) (brWritten r)) @?= 3
  ]
