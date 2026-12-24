-- | The markup of the terms of the index in the outputs (root ADR 0789).
module IndexMarkupOutputsSpec (indexMarkupOutputTests) where

import Codec.Archive.Zip (eRelativePath, fromEntry, toArchive, zEntries)
import Control.Monad (forM_)
import Data.ByteString.Lazy qualified as BL
import Data.List (isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Driver
import Golem.Layout.Japanese (BoxKind (..), boxKind)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Syntax
import Golem.Typeset (PdfLayout (..), SetLine (..))
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

indexMarkupOutputTests :: [TestTree]
indexMarkupOutputTests =
  [ testCase "root ADR 0789 A1: S and M stand each on its own in an index set vertically" $ do
      let uprightBoxes source = do
            (_, layout) <- layoutMini pdfStyle source [] >>= either (assertFailure . show) pure
            pure [bcText c | sl <- Map.elems (plLines layout), Box _ c <- lineItems (slLine sl), boxKind c == KindUpright]
      -- one mark has the markup; the entry and the reference to it are set as that mark
      uprightBoxes "本文[index reading=えすえむ: SM][index reading=えすえむ: [upright: SM]]。\n\n@index\n" >>= (@?= ["S", "M"])
      uprightBoxes "本文[index reading=えすえむ: [upright: SM]][index reading=なわ see=SM: 縄]。\n\n@index\n" >>= (@?= ["S", "M", "S", "M"])
      uprightBoxes "本文[index reading=みせ sub=\"[upright: SM]の店\" sub-reading=えすえむのみせ: 店]。\n\n@index\n" >>= (@?= ["S", "M"])
      uprightBoxes "本文[index reading=えすえむ: SM]。\n\n@index\n" >>= (@?= []),
    testCase "root ADR 0789 A2: the index of the HTML and the EPUB has the markup of the text" $
      withSystemTempDirectory "golem-0789-outputs" $ \tmp -> do
        let terms = ["[upright: SM]", "[math: E=mc^2]", "[ruby くみはん: 組版]", "[strong: 強]い", "[color accent: 色]"]
            marks = T.concat ["[index reading=よみ" <> T.pack (show n) <> ": " <> term <> "]" | (n, term) <- zip [1 :: Int ..] terms]
            source = T.concat ["始" <> term <> "終\n\n" | term <- terms] <> "印" <> marks <> "\n\n@index\n"
            manifest = miniManifest <> "\n[targets.html]\n\n[targets.epub]\n"
            style = horizontalStyle <> "\n[color.swatches]\naccent = { cmyk = [0, 80, 100, 0] }\n"
        writeProject tmp manifest style source []
        result <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        assertEqual "no output errors" [] [(diagCode d, diagMessage d) | d <- brDiagnostics result, isError d]
        html <- TIO.readFile (tmp </> "build/html/a.html")
        archive <- toArchive <$> BL.readFile (tmp </> "build/epub/book.epub")
        let epub = T.concat [TE.decodeUtf8 (BL.toStrict (fromEntry entry)) | entry <- zEntries archive, ".xhtml" `isSuffixOf` eRelativePath entry]
        forM_ [("HTML", html), ("EPUB", epub)] $ \(name, page) -> do
          let inText = [T.takeWhile (/= '終') rest | (_, rest) <- map (T.splitAt 1) (map snd (T.breakOnAll "始" page))]
              (_, index) = T.breakOn "class=\"index" page
          length inText @?= length terms
          forM_ inText $ \shape -> assertBool (name <> ": " <> T.unpack shape <> "\n" <> T.unpack index) (shape `T.isInfixOf` index)
  ]
