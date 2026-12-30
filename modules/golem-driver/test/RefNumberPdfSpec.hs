{- | No break between the number of a [ref-number] and an ideograph right
before it (root ADR 0653), in a book: the reference resolved to the
number of a heading, at every place in a line of 12 characters.

I3 compares the lines with those of the same paragraph with the number
written as plain text, which is what a resolved [ref-number] was set as
before the ADR.
-}
module RefNumberPdfSpec (refNumberPdfTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.LayoutSpec (pageGeometry)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Syntax
import Golem.Typeset (PdfInput (..), PdfLayout (..), SetLine (..), layoutPdf)
import Support
import Test.Tasty
import Test.Tasty.HUnit

refNumberPdfTests :: TestTree
refNumberPdfTests =
  testGroup
    "no break between [ref-number] and an ideograph before it in the PDF (root ADR 0653)"
    [ testCase "root ADR 0653 I1: 図 and the first character of the number are on one line, 図 at every place of a line" $ do
        number <- numberOf
        bad <- fmap concat . mapM (\n -> do ls <- bodyLines (paragraph n "図"); pure [(n, ls) | not (sameLine "図" number ls)]) $ [0 .. 13]
        bad @?= [],
      testCase "root ADR 0653 I3: after a kana or a space, the lines are those of the number written as plain text" $ do
        number <- numberOf
        forM' ["これは", "図 "] $ \before ->
          forM' [0 .. 13] $ \n -> do
            withRef <- bodyLines (paragraph n before)
            plain <- bodyLines (T.replicate n "あ" <> before <> number <> T.replicate 20 "い")
            withRef @?= plain,
      testCase "root ADR 0851 I1: the lines of a reference with form=auto are those of one without form=" $
        forM' [0 .. 13] $ \n -> do
          let written form = bodyLines (T.replicate n "あ" <> "図[ref-number h" <> form <> "]" <> T.replicate 20 "い")
          auto <- written " form=auto"
          none <- written ""
          auto @?= none,
      testCase "root ADR 0851 I2, I3: in vertical text form=full and form=bare are the characters of the format, not in the notation of [numbers]" $ do
        let style = TE.encodeUtf8 "[page]\nsize = \"A5\"\nbinding = \"right\"\nwriting-mode = \"vertical\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 10\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[headings.1]\nnumber = \"第{n}章\"\n"
            paragraphOf body = do
              ls <- linesOf style [("a.gm", "@label h\n# 章\n\n" <> body <> "\n")]
              pure (T.concat (drop 1 [T.concat [bcText c | Box _ c <- its] | (_, its) <- ls]))
        texts <- mapM paragraphOf ["あ[ref-number h]い", "あ[ref-number h form=full]い", "あ[ref-number h form=bare]い"]
        texts @?= ["あ一い", "あ第1章い", "あ1い"]
    ]
  where
    forM' xs f = mapM_ f xs
    paragraph n before = T.replicate n "あ" <> before <> "[ref-number h]" <> T.replicate 20 "い"
    -- the number [ref-number h] sets: what the lines hold between これは and で
    numberOf = do
      ls <- bodyLines "これは[ref-number h]で"
      pure (T.takeWhile (/= 'で') (T.drop 3 (T.concat ls)))

-- | Whether the last character given and the first character of the number are on one line.
sameLine :: Text -> Text -> [Text] -> Bool
sameLine before number = any ((before <> T.take 1 number) `T.isInfixOf`)

-- | The text of the lines of the paragraph after a heading labelled h, in a book of lines of 12 characters.
bodyLines :: Text -> IO [Text]
bodyLines body = do
  ls <- linesOf horizontalStyle [("a.gm", "@label h\n# 章\n\n" <> body <> "\n")]
  pure (drop 1 [T.concat [bcText c | Box _ c <- its] | (_, its) <- ls])

-- | The lines of the chapters laid out in the style given, each as the file of its line and its items.
linesOf :: BS.ByteString -> [(FilePath, Text)] -> IO [(FileId, [Item])]
linesOf style chapters = withChapters (withBodyFont style) chapters [] $ \tmp -> do
  writeFiles tmp fakeFontFiles
  ev <- evaluateProject Dev tmp
  e <- either (assertFailure . show . pfDiagnostics) pure ev
  book <- case (evBook e, filter isError (evDiagnostics e)) of
    (Just b, []) -> pure b
    (_, errs) -> assertFailure (show [(diagCode d, diagMessage d) | d <- errs])
  geom <- either (assertFailure . show) pure (pageGeometry (FileId 0) False (evStyle e))
  r <- layoutPdf (PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e) (manuscriptPaths e) Nothing) geom fakeFonts
  pl <- either (assertFailure . show) pure r
  pure [(maybe (FileId (-1)) snd (Map.lookupLE lid (plLineFiles pl)), lineItems (slLine sl)) | (lid, sl) <- Map.toList (plLines pl)]
