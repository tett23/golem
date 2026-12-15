-- | The text of a frame going on in the frames of [frame-links] (root ADR 0674).
module FrameLinksSpec (frameLinkTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (isSuffixOf)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import FramesSpec (frameDef, layoutCodes)
import Golem.Driver
import Golem.Layout.Paginate (PageOutAt (..))
import Golem.Syntax
import Golem.Typeset (PdfLayout (..), PlacedFrame (..))
import Support
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | A rectangle of the frame keys, in pt.
rectKeys :: Integer -> Integer -> Integer -> Integer -> T.Text
rectKeys x y w h = T.pack (concat ["x = \"", show x, "pt\"\ny = \"", show y, "pt\"\nwidth = \"", show w, "pt\"\nheight = \"", show h, "pt\"\n"])

{- | horizontalStyle with three frames: lead and middle of two lines of ten
characters, end of two lines of eight; the links, and the keys of each frame.
-}
linkedStyle :: (T.Text -> T.Text) -> BS.ByteString -> BS.ByteString
linkedStyle extra links =
  horizontalStyle
    <> mconcat [frameDef n (keys <> extra n) | (n, keys) <- [("lead", rectKeys 20 20 100 25), ("middle", rectKeys 20 80 100 25), ("end", rectKeys 20 140 80 25)]]
    <> links

-- | lead to middle to end on the same page.
chain :: BS.ByteString
chain = "\n[frame-links.lead]\nnext = \"middle\"\n\n[frame-links.middle]\nnext = \"end\"\n"

-- | A @frame lead with a paragraph after a paragraph of the body.
inLead :: T.Text -> T.Text
inLead t = "前。\n\n@frame lead\n  " <> t <> "\n\n後。\n"

-- | n characters of the text, each told apart.
chars :: Int -> T.Text
chars n = T.take n (T.replicate 10 "あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをん")

-- | The page and the text of each frame of a name, in the order of the pages.
textOf :: T.Text -> PdfLayout -> [(Int, T.Text)]
textOf name pl = [(n, T.concat [setLineText sl | (_, sl) <- pfrLines f]) | (n, fs) <- Map.toList (plFrames pl), f <- fs, pfrName f == name]

-- | The G07139 of a layout.
overflows :: PdfLayout -> [Diagnostic]
overflows pl = [d | d <- plNotices pl, diagCode d == DiagnosticCode "G07139"]

pageCount :: PdfLayout -> Int
pageCount pl = maximum (0 : map poNumber (plPages pl))

frameLinkTests :: TestTree
frameLinkTests =
  testGroup
    "frame links (root ADR 0674)"
    [ testCase "root_adr0674_i1_thread: text that just fits the first frame does not go on, and its links are empty" $ do
        (_, pl) <- layoutOk (linkedStyle (const "") chain) (inLead (chars 20)) []
        (textOf "lead" pl, textOf "middle" pl, textOf "end" pl) @?= ([(1, chars 20)], [(1, "")], [(1, "")])
        overflows pl @?= [],
      testCase "root_adr0674_i1_thread: a line more goes on at the top of the next frame, the text neither doubled nor lost" $ do
        (_, pl) <- layoutOk (linkedStyle (const "") chain) (inLead (chars 30)) []
        (textOf "lead" pl, textOf "middle" pl, textOf "end" pl) @?= ([(1, chars 20)], [(1, T.drop 20 (chars 30))], [(1, "")])
        overflows pl @?= [],
      testCase "root_adr0674_i1_thread: a frame no line goes in passes the same text on, and a narrower frame breaks it again" $ do
        let short = replaceIn "y = \"80pt\"\nwidth = \"100pt\"\nheight = \"25pt\"" "y = \"80pt\"\nwidth = \"100pt\"\nheight = \"4pt\"" (linkedStyle (const "") chain)
        (_, pl) <- layoutOk short (inLead (chars 32)) []
        (textOf "lead" pl, textOf "middle" pl, textOf "end" pl) @?= ([(1, chars 20)], [(1, "")], [(1, T.drop 20 (chars 32))])
        overflows pl @?= [],
      testCase "root_adr0674_i1_thread: the rest of a paragraph does not take its drop cap again" $ do
        let style = linkedStyle (const "paragraph-style = \"initial\"\n") chain <> "\n[paragraph-styles.initial]\ndrop-lines = 2\n"
            linesOf name pl = [setLineText sl | (_, fs) <- Map.toList (plFrames pl), f <- fs, pfrName f == name, (_, sl) <- pfrLines f]
        (_, pl) <- layoutOk style (inLead (chars 30)) []
        assertBool "the lines beside the drop cap are shorter" (all ((< 10) . T.length) (linesOf "lead" pl))
        case linesOf "middle" pl of
          first : _ -> T.length first @?= 10
          [] -> assertFailure "no line in middle"
        assertBool "the rest in order" (T.concat (linesOf "middle" pl) `T.isSuffixOf` chars 30),
      testCase "root_adr0674_i1_thread: in vertical frames the text goes on in the same way" $ do
        let vertical = linkedStyle (const "writing-mode = \"vertical\"\n") chain
            swapped = replaceIn "width = \"100pt\"\nheight = \"25pt\"" "width = \"25pt\"\nheight = \"100pt\"" vertical
        (_, pl) <- layoutOk swapped (inLead (chars 30)) []
        (map snd (textOf "lead" pl), map snd (textOf "middle" pl)) @?= ([chars 20], [T.drop 20 (chars 30)]),
      testCase "root_adr0674_i1_thread: a page offset of 1 puts the next frame on the next page, and a page is added after the last only for text" $ do
        let toEnd = linkedStyle (const "") "\n[frame-links.lead]\nnext = \"end\"\npage-offset = 1\n"
        (_, two) <- layoutOk toEnd (inLead (chars 30) <> fillers 40) []
        (textOf "lead" two, textOf "end" two) @?= ([(1, chars 20)], [(2, T.drop 20 (chars 30))])
        (_, added) <- layoutOk toEnd (inLead (chars 30)) []
        (pageCount added, textOf "end" added) @?= (2, [(2, T.drop 20 (chars 30))])
        (_, fits) <- layoutOk toEnd (inLead (chars 20)) []
        (pageCount fits, textOf "end" fits) @?= (1, [])
        -- the PDF has the page added
        withSystemTempDirectory "golem-frame-links" $ \tmp -> do
          writeProject tmp miniManifest toEnd (inLead (chars 30)) fakeFontFiles
          r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
          [diagMessage d | d <- brDiagnostics r, isError d] @?= []
          pdfs <- traverse BS.readFile (filter (".pdf" `isSuffixOf`) (brWritten r))
          pages <- traverse pageContents pdfs
          map length pages @?= [2],
      testCase "root_adr0674_i1_thread: the next frame of a link is not put by a @frame (G03393)" $ do
        r <- layoutMini (linkedStyle (const "") chain) "前。\n\n@frame middle\n  中。\n\n後。\n" []
        layoutCodes r @?= ["G03393"],
      testCase "root_adr0674_i1_thread: HTML has the text of the frame once, where it is" $
        withSystemTempDirectory "golem-frame-links" $ \tmp -> do
          writeProject tmp (miniManifest <> "\n[targets.html]\n") (linkedStyle (const "") chain) (inLead (chars 30)) fakeFontFiles
          r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml], optFonts = fakeProvider}
          htmls <- traverse BS.readFile (filter (".html" `isSuffixOf`) (brWritten r))
          sum [T.count (chars 30) (TE.decodeUtf8 h) | h <- htmls] @?= 1,
      testCase "root_adr0674_i2_last: a character past the last frame is one G07139, a warning, and the lines that fit stay" $ do
        (_, pl) <- layoutOk (linkedStyle (const "") "\n[frame-links.lead]\nnext = \"middle\"\n") (inLead (chars 41)) []
        map diagSeverity (overflows pl) @?= [Warning]
        (textOf "lead" pl, textOf "middle" pl) @?= ([(1, chars 20)], [(1, T.take 20 (T.drop 20 (chars 41)))]),
      testCase "root_adr0674_i2_last: a frame without links a line over is the same rule" $ do
        (_, pl) <- layoutOk (linkedStyle (const "") "") (inLead (chars 21)) []
        map diagSeverity (overflows pl) @?= [Warning]
        textOf "lead" pl @?= [(1, chars 20)],
      testCase "root_adr0674_i2_last: a frame of a master page over on each page is one G07139 with its pages" $ do
        let style = linkedStyle (\n -> if n == "lead" then "text = \"" <> chars 21 <> "\"\n" else "") "\n[masters.body]\nframes = [\"lead\"]\n"
        (_, pl) <- layoutOk style (fillers 40) []
        map (lookup "occurrences" . diagFacts) (overflows pl) @?= [Just (FactInts [1, 2])],
      testCase "root_adr0674_i2_last: dev writes the PDF with the warning, prod stops it with the error" $
        forM_ [(Dev, Warning, True), (Prod, Error, False)] $ \(profile, severity, written) ->
          withSystemTempDirectory "golem-frame-links" $ \tmp -> do
            writeProject tmp miniManifest (linkedStyle (const "") "") (inLead (chars 21)) fakeFontFiles
            r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider, optProfile = profile}
            [diagSeverity d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G07139"] @?= [severity]
            any (".pdf" `isSuffixOf`) (brWritten r) @?= written,
      testCase "root_adr0674_a1_facts: G07139 has the frames passed, their pages and rectangles, the first and the last character left and how many" $ do
        let source = inLead (chars 43)
            bytes = TE.encodeUtf8 source
            at ch = BS.length (fst (BS.breakSubstring (TE.encodeUtf8 ch) bytes))
        (_, pl) <- layoutOk (linkedStyle (const "") "\n[frame-links.lead]\nnext = \"middle\"\n") source []
        case overflows pl of
          [d] -> do
            let facts = diagFacts d
            lookup "origin" facts @?= Just (FactText "lead")
            lookup "frames" facts @?= Just (FactTexts ["lead", "middle"])
            lookup "pages" facts @?= Just (FactInts [1, 1])
            fmap (\case FactInts xs -> length xs; _ -> 0) (lookup "rects" facts) @?= Just 8
            lookup "first" facts @?= Just (FactInts (map fromIntegral [at (T.drop 40 (chars 41)), at (T.drop 41 (chars 42))]))
            lookup "last" facts @?= Just (FactInts (map fromIntegral [at (T.drop 42 (chars 43)), at (T.drop 42 (chars 43)) + 3]))
            lookup "remaining" facts @?= Just (FactInt 3)
          ds -> assertFailure (show ds)
        -- the same text with a frame more fits, and the warning goes
        (_, fits) <- layoutOk (linkedStyle (const "") chain) source []
        overflows fits @?= []
    ]
