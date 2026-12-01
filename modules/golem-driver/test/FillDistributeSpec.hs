{- | [fill] and [distribute] in the PDF (root ADR 0491): the lines they
make, G07146 and G07147, in golem build and in golem check alike.
-}
module FillDistributeSpec (fillDistributeTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..), placeLine)
import Golem.Length (Sp (..))
import Golem.Syntax
import Golem.Typeset (PdfLayout (..), SetLine (..))
import Support
import Data.Text.IO qualified as TIO
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

fs :: Sp
fs = 655360

-- | horizontalStyle (12 characters of 10pt a line) with the paragraph style title of fit-characters = 4.
fitStyle :: BS.ByteString
fitStyle = horizontalStyle <> "\n[paragraph-styles.title]\nfirst-line-indent = \"0zw\"\nfit-characters = 4\n"

-- | horizontalStyle with the paragraph style d of align = "distributed" and no indent.
distributedStyle :: BS.ByteString
distributedStyle = horizontalStyle <> "\n[paragraph-styles.d]\nfirst-line-indent = \"0zw\"\nalign = \"distributed\"\n"

{- | I5: a line spread between its graphemes: the characters from its
start to its end, the spaces between them 1sp apart at most; one
character at the centre.
-}
i5 :: SetLine -> Assertion
i5 sl = case placedOf sl of
  [(s, e)] -> do
    let target = lineTarget (slLine sl)
    assertBool ("at the centre: " <> show (s, e, target)) (abs ((s - 0) - (target - e)) <= 1)
  ps@(_ : _) -> do
    fmap fst (listToMaybe ps) @?= Just 0
    fmap snd (lastOf ps) @?= Just (lineTarget (slLine sl))
    let gs = gapsOf sl
    assertBool ("the spaces differ by 1sp at most: " <> show gs) (maximum gs - minimum gs <= 1)
  [] -> assertFailure "no character"

-- | The lines of a layout, in order.
linesOf :: PdfLayout -> [SetLine]
linesOf = Map.elems . plLines

-- | The texts of the boxes of a line that show characters.
textsOf :: SetLine -> [T.Text]
textsOf sl = [bcText c | Box _ c <- lineItems (slLine sl), not (T.null (bcText c))]

-- | Where the boxes of characters of a line start and end, as the line is placed.
placedOf :: SetLine -> [(Sp, Sp)]
placedOf sl = [(x, x + w) | (Box w c, x) <- placeLine (slLine sl), not (T.null (bcText c))]

-- | The spaces between the boxes of characters of a line.
gapsOf :: SetLine -> [Sp]
gapsOf sl = let ps = placedOf sl in zipWith (\(_, e) (s, _) -> s - e) ps (drop 1 ps)

lastOf :: [a] -> Maybe a
lastOf = \case
  [] -> Nothing
  xs -> Just (last xs)

-- | The byte offset of the first @needle@ in @src@.
offsetIn :: T.Text -> T.Text -> Int
offsetIn src needle = BS.length (TE.encodeUtf8 (fst (T.breakOn needle src)))

-- | The diagnostics of a build of a one-chapter project to PDF, or of golem check.
buildDiagnostics :: Bool -> BS.ByteString -> T.Text -> IO [Diagnostic]
buildDiagnostics check style source = withSystemTempDirectory "golem-fill" $ \tmp -> do
  writeProject tmp miniManifest style source []
  brDiagnostics <$> build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider, optCheckOnly = check}

-- | The severity, the start and the message of each diagnostic of a code.
sites :: T.Text -> [Diagnostic] -> [(Severity, Int, T.Text)]
sites c ds = [(diagSeverity d, spanStart (diagSpan d), diagMessage d) | d <- diagnosticsOf c ds]

fillDistributeTests :: [TestTree]
fillDistributeTests =
  [ testCase "root ADR 0491 I3: [distribute 5zw: 東京都] in a line: the characters 1zw apart" $ do
      (_, pl) <- layoutOk horizontalStyle "前[distribute 5zw: 東京都]後\n" []
      case linesOf pl of
        [sl] -> do
          textsOf sl @?= ["前", "東", "京", "都", "後"]
          gapsOf sl @?= [0, fs, fs, 0]
        ls -> assertFailure (show (length ls)),
    testCase "root ADR 0491 I1: 本文[fill]署名: 署名 at the end of the line" $ do
      (_, pl) <- layoutOk horizontalStyle "本文[fill]署名\n" []
      case linesOf pl of
        [sl] -> do
          textsOf sl @?= ["本", "文", "署", "名"]
          fmap snd (lastOf (placedOf sl)) @?= Just (lineTarget (slLine sl))
          assertBool "a space between 文 and 署" (gapsOf sl !! 1 > 0)
        ls -> assertFailure (show (length ls)),
    testCase "root ADR 0491 I4: G07146 once at a distribute too short for its phrase, in golem build and golem check alike" $ do
      let src = "前[distribute 2zw: 東京都]後\n\n[distribute 5zw: 東京都]\n"
      built <- buildDiagnostics False horizontalStyle src
      checked <- buildDiagnostics True horizontalStyle src
      sites "G07146" built @?= [(Warning, offsetIn src "[distribute 2zw", "語句が distribute の幅 2zw に収まらないので、割り付けません")]
      sites "G07146" checked @?= sites "G07146" built,
    testCase "root ADR 0491 I4: the phrase too long for its width set at its natural length" $ do
      (_, pl) <- layoutOk horizontalStyle "前[distribute 2zw: 東京都]後\n" []
      case linesOf pl of
        [sl] -> do
          textsOf sl @?= ["前", "東", "京", "都", "後"]
          gapsOf sl @?= [0, 0, 0, 0]
        ls -> assertFailure (show (length ls)),
    testCase "root ADR 0491: G07147 at each fill of a paragraph of fit-characters, in golem build and golem check alike" $ do
      let src = "@style title\n目[fill]次\n"
      built <- buildDiagnostics False fitStyle src
      checked <- buildDiagnostics True fitStyle src
      sites "G07147" built @?= [(Error, offsetIn src "[fill]", "fit-characters の段落には fill を置けません")]
      sites "G07147" checked @?= sites "G07147" built,
    testCase "root ADR 0491 I3: a distribute in a paragraph of fit-characters is one grapheme, its length kept" $ do
      (_, pl) <- layoutOk fitStyle "@style title\n[distribute 2zw: 目]次\n" []
      case linesOf pl of
        [sl] -> sum [w | Box w _ <- lineItems (slLine sl)] @?= 4 * fs
        ls -> assertFailure (show (length ls)),
    testCase "root ADR 0491 I5: a distributed paragraph of three lines: every line from its start to its end" $ do
      (_, pl) <- layoutOk distributedStyle ("@style d\n" <> T.replicate 26 "あ" <> "\n") []
      length (linesOf pl) @?= 3
      mapM_ i5 (linesOf pl),
    testCase "root ADR 0491 I5: a distributed paragraph of one line fills the line" $ do
      (_, pl) <- layoutOk distributedStyle "@style d\n東京都\n" []
      case linesOf pl of
        [sl] -> do
          i5 sl
          gapsOf sl @?= [Sp (unSp (9 * fs) `div` 2), Sp (unSp (9 * fs) `div` 2)]
        ls -> assertFailure (show (length ls)),
    testCase "root ADR 0491 I5: the last line of one character at the centre, of two at both ends" $ do
      (_, one) <- layoutOk distributedStyle ("@style d\n" <> T.replicate 13 "あ" <> "\n") []
      mapM_ i5 (linesOf one)
      (_, two) <- layoutOk distributedStyle ("@style d\n" <> T.replicate 14 "あ" <> "\n") []
      mapM_ i5 (linesOf two)
      map (length . textsOf) (linesOf two) @?= [12, 2],
    testCase "root ADR 0491 I5: a full stop hung at the end of a distributed line keeps hanging, the other characters spread to the end" $ do
      let style = distributedStyle <> "\n[composition]\nhanging-punctuation = true\n"
      (_, pl) <- layoutOk style ("@style d\n" <> T.replicate 11 "あ" <> "い。う\n") []
      case linesOf pl of
        sl : _ -> do
          let ps = placedOf sl
              target = lineTarget (slLine sl)
          textsOf sl @?= T.chunksOf 1 (T.replicate 11 "あ" <> "い。")
          fmap snd (lastOf (init ps)) @?= Just target
          fmap fst (lastOf ps) @?= Just target
        [] -> assertFailure "no line",
    testCase "root ADR 0491 I5: a distributed paragraph in vertical text" $ do
      (_, pl) <- layoutOk (pdfStyle <> "\n[paragraph-styles.d]\nfirst-line-indent = \"0zw\"\nalign = \"distributed\"\n") "@style d\n東京都\n" []
      mapM_ i5 (linesOf pl),
    testCase "root ADR 0491 I3, I5: a distribute in a distributed paragraph is one grapheme, its box of 4zw kept" $ do
      (_, pl) <- layoutOk distributedStyle "@style d\n[distribute 4zw: 本文]末\n" []
      case linesOf pl of
        [sl] -> do
          textsOf sl @?= ["本", "文", "末"]
          -- 本 and 文 at the ends of the box of 4zw, 末 at the end of the line
          gapsOf sl @?= [2 * fs, 7 * fs]
        ls -> assertFailure (show (length ls)),
    testCase "root ADR 0491 I7: HTML writes text-align-last: justify for a distributed paragraph style" $ withSystemTempDirectory "golem-distributed-css" $ \tmp -> do
      writeProject tmp (miniManifest <> "\n[targets.html]\n") distributedStyle "@style d\n東京都\n" []
      r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml], optFonts = fakeProvider}
      filter isError (brDiagnostics r) @?= []
      css <- TIO.readFile (tmp </> "build/html/style.css")
      assertBool (T.unpack css) ("text-align: justify; text-align-last: justify; text-justify: inter-character;" `T.isInfixOf` css)
  ]
