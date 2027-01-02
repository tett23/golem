{- | The master pages that a manuscript selects with @master, and the body
frames of master pages (root ADR 0530).

The books are A5 and horizontal (horizontalStyle: 12 characters of 10pt,
30 lines of 15pt). Each master page puts a frame of one character in the
corner of the page, so that the master page of a page is told by the
text of its frames: 本 for body, 甲 for a, 乙 for b.
-}
module MasterPagesSpec (masterPagesTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver (BuildOptions (..), BuildResult (..), PreflightOptions (..), PreflightResult (..), Target (..), build, defaultOptions, defaultPreflightOptions, preflight)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.LayoutSpec (PageGeometry (..), Rect (..))
import Golem.Length (Unit (..), toSp)
import Golem.Preflight.View (LineView (..), PageView (..), View (..))
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), isError)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.Typeset (PdfLayout (..), PlacedFrame (..), SetLine (..))
import Support
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The frames of the corner and the master pages body, a and b, each with its frame, and more.
masterStyle :: BS.ByteString -> BS.ByteString
masterStyle extra =
  horizontalStyle
    <> TE.encodeUtf8
      ( T.concat
          [ "\n[frames." <> n <> "]\nx = \"20pt\"\ny = \"20pt\"\nwidth = \"100pt\"\nheight = \"25pt\"\ntext = \"" <> t <> "\"\n"
          | (n, t) <- [("fbody", "本"), ("fa", "甲"), ("fb", "乙")]
          ]
      )
    <> "\n[masters.body]\nframes = [\"fbody\"]\n\n[masters.a]\nframes = [\"fa\"]\n\n[masters.b]\nframes = [\"fb\"]\n"
    <> extra

-- | The text of the corner frames of each page, in the order of the pages.
mastersOf :: PdfLayout -> [T.Text]
mastersOf pl =
  [ T.concat [T.concat [lineText sl | (_, sl) <- pfrLines f] | f <- Map.findWithDefault [] n (plFrames pl), pfrName f `elem` ["fbody", "fa", "fb"]]
  | n <- pageNumbers pl
  ]

lineText :: SetLine -> T.Text
lineText sl = T.concat [bcText c | Box _ c <- lineItems (slLine sl)]

pageNumbers :: PdfLayout -> [Int]
pageNumbers pl = Map.keys (Map.fromList [(poNumber p, ()) | p <- plPages pl])

-- | The lines of each page, by their ids, in the order of the pages.
pageLineIds :: PdfLayout -> [(Int, [Int])]
pageLineIds pl = Map.toList (Map.fromListWith (flip (<>)) [(poNumber p, [l | (_, SLine l) <- poSlots p]) | p <- plPages pl])

-- | A manifest of the chapters a.gm and b.gm, the PDF its target, with the entries written as TOML.
twoChapters :: [T.Text] -> BS.ByteString
twoChapters entries = TE.encodeUtf8 (T.replace "chapters = [\"a.gm\", \"b.gm\"]" ("chapters = [" <> T.intercalate ", " entries <> "]") (manifestToml testManifest {tmChapters = ["a.gm", "b.gm"], tmTargets = ["pdf"]}))

-- | The layout of a project of two chapters.
layoutTwo :: [T.Text] -> BS.ByteString -> T.Text -> T.Text -> IO PdfLayout
layoutTwo entries style a b = snd <$> layoutHeads (twoChapters entries) style [("a.gm", a), ("b.gm", b)]

-- | The frame main of 120pt (the measure of the type area), from 100pt down the page, of a height.
mainFrame :: T.Text -> BS.ByteString
mainFrame height = TE.encodeUtf8 ("\n[frames.main]\nx = \"20mm\"\ny = \"100pt\"\nwidth = \"120pt\"\nheight = \"" <> height <> "\"\n")

-- | The master page tall, whose body goes into the frame main.
tallMaster :: T.Text -> BS.ByteString
tallMaster height = mainFrame height <> "\n[masters.tall]\nframes = [\"main\"]\nbody-frame = \"main\"\n"

-- | The view of golem preflight of a one-chapter project.
viewOf :: BS.ByteString -> T.Text -> IO View
viewOf style source = withSystemTempDirectory "golem-masters" $ \tmp -> do
  writeProject tmp miniManifest style source []
  p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
  maybe (assertFailure (show (prDiagnostics p))) pure (prView p)

-- | Whether a rectangle is inside another, the edges included.
inside :: Rect -> Rect -> Bool
inside (Rect x y w h) (Rect bx by bw bh) = x >= bx && y >= by && x + w <= bx + bw && y + h <= by + bh

masterPagesTests :: [TestTree]
masterPagesTests =
  [ testCase "root ADR 0530 I2: @master at the start of the file selects the master page of every page" $ do
      (_, pl) <- layoutOk (masterStyle "") ("@master a\n\n" <> longPara 80) []
      let ms = mastersOf pl
      assertBool "three pages or more" (length ms >= 3)
      ms @?= map (const "甲") ms,
    testCase "root ADR 0530 I2, I3: @master in the middle of the second page selects the master page from the third, and the pages are broken as without it" $ do
      let before = longPara 45
          rest = longPara 80
      (_, with) <- layoutOk (masterStyle "") (before <> "@master b\n\n" <> rest) []
      (_, without) <- layoutOk (masterStyle "") (before <> rest) []
      let ms = mastersOf with
      assertBool "four pages or more" (length ms >= 4)
      ms @?= ["本", "本"] <> map (const "乙") (drop 2 ms)
      pageLineIds with @?= pageLineIds without,
    testCase "root ADR 0530 I2: @master right after @page-break selects the master page of the page after the break" $ do
      (_, pl) <- layoutOk (masterStyle "") (longPara 10 <> "@page-break\n\n@master b\n\n" <> longPara 10) []
      mastersOf pl @?= ["本", "乙"],
    testGroup
      "golem-driver ADR 0014, root ADR 0530 I2: a page whose first line goes on from beside the wrapped figure of the file before has the master page of the file of the line"
      [ testCase (T.unpack alignment <> ", " <> what) $ do
          let style = replaceIn "[page.grid]" ("[page.grid]\nalignment = \"" <> alignment <> "\"") (masterStyle "")
              figure = "@nonumber\n@figure box.svg alt=\"t\" wrap=end width=2zw\n"
          (_, pl) <- layoutHeads (twoChapters ["\"a.gm\"", "{ file = \"b.gm\", master = \"a\" }"]) style [("a.gm", before <> figure), ("b.gm", source), ("box.svg", "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 10 10\"><rect width=\"10\" height=\"10\"/></svg>")]
          let ms = mastersOf pl
          assertBool "the figure is the last of a.gm, and b.gm goes on for a page or more" (length ms > length expected)
          ms @?= take (length ms) (expected <> repeat rest)
      | alignment <- ["grid", "free"],
        (what, before, source, expected, rest) <-
          [ ("one paragraph", longPara 10, longPara 80, ["本"], "甲"),
            ("two paragraphs beside the figure", longPara 10, "本\n\n" <> longPara 80, ["本"], "甲"),
            ("the figure at the top of a page", longPara 10 <> "@page-break\n\n", longPara 80, ["本"], "甲"),
            ("@master in the file of the line", longPara 10, "@master b\n\n" <> longPara 80, ["本"], "乙")
          ]
      ],
    testCase "root ADR 0530 I2: @master does not reach the next file, which has the master page of the manifest" $ do
      pl <- layoutTwo ["\"a.gm\"", "\"b.gm\""] (masterStyle "") ("@master b\n\n" <> longPara 10) ("@page-break\n\n" <> longPara 10)
      mastersOf pl @?= ["乙", "本"]
      pl' <- layoutTwo ["\"a.gm\"", "{ file = \"b.gm\", master = \"a\" }"] (masterStyle "") ("@master b\n\n" <> longPara 10) ("@page-break\n\n" <> longPara 10)
      mastersOf pl' @?= ["乙", "甲"],
    testCase "root ADR 0530 I3: master pages without body frames break the pages as without @master" $ do
      let src m = longPara 20 <> m <> longPara 30 <> m <> longPara 40
      (_, with) <- layoutOk (masterStyle "") (src "@master a\n\n") []
      (_, without) <- layoutOk (masterStyle "") (src "") []
      pageLineIds with @?= pageLineIds without,
    testCase "root ADR 0530 I6: the lines of a page of a master frame lower than the type area are inside the frame" $ do
      let style = masterStyle (tallMaster "145pt")
          source = "@master tall\n\n" <> longPara 30
      (geom, _) <- layoutOk style source []
      v <- viewOf style source
      let ph = snd (pgPageSize geom)
          frame = Rect (toSp Mm 20) (ph - toSp Pt 245) (toSp Pt 120) (toSp Pt 145)
          body = [(pvIndex p, lvRect l) | p <- vwPages v, l <- pvLines p, lvKind l == "本文の行"]
      length body @?= 25
      forM_ body $ \(n, r) -> assertBool (show (n, r, frame)) (r `inside` frame),
    testCase "root ADR 0530 I6: a master frame exactly (L - 1) × P + F across the lines holds L lines in a column" $ do
      -- 9 × 15pt + 10pt: 10 lines
      (_, pl) <- layoutOk (masterStyle (tallMaster "145pt")) ("@master tall\n\n" <> longPara 30) []
      map (length . snd) (pageLineIds pl) @?= [10, 10, 5],
    testCase "root ADR 0530 I6: a master frame 1sp shorter than (L - 1) × P + F holds L - 1 lines in a column" $ do
      -- 145pt less 1sp: 9 lines
      (_, pl) <- layoutOk (masterStyle (tallMaster "144.9999847412109375pt")) ("@master tall\n\n" <> longPara 30) []
      map (length . snd) (pageLineIds pl) @?= [9, 9, 7],
    testCase "root ADR 0530 I6: the body-frame of a chapter of the manifest is the master frame of the pages of its file that @master does not select" $ do
      let style = replaceIn "frames = [\"fbody\"]" "frames = [\"fbody\", \"main\"]" (masterStyle (mainFrame "145pt"))
      pl <- layoutTwo ["{ file = \"a.gm\", body-frame = \"main\" }", "\"b.gm\""] style (longPara 30 <> "@master b\n\n" <> longPara 30) ("@page-break\n\n" <> longPara 30)
      -- a.gm: 50 lines, 10 a page in the frame, then the 20 after @master on a page of b; b.gm: 25 on a page of the type area
      map (length . snd) (pageLineIds pl) @?= [10, 10, 10, 20, 25]
      mastersOf pl @?= ["本", "本", "本", "乙", "本"],
    testCase "root ADR 0530 I7: @master of a name [masters] does not have is G02334 alone" $ do
      (codes, _) <- buildMini fakeProvider False (masterStyle "") "@master none-such\n\n本文。\n" []
      codes @?= [DiagnosticCode "G02334"],
    testCase "root ADR 0530 I7: a body-frame of the manifest not in the frames of the master page of its file is G03319 alone" $
      withSystemTempDirectory "golem-masters" $ \tmp -> do
        writeProject tmp (TE.encodeUtf8 (T.replace "chapters = [\"a.gm\"]" "chapters = [{ file = \"a.gm\", body-frame = \"main\" }]" (manifestToml testManifest {tmTargets = ["pdf"]}))) (masterStyle (mainFrame "145pt")) "本文。\n" []
        r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
        map diagCode (filter isError (brDiagnostics r)) @?= [DiagnosticCode "G03319"],
    testCase "root ADR 0712 I1: in the free alignment a master frame of the same L as the type area breaks pages as without @master" $ do
      let free = TE.encodeUtf8 . T.replace "[page.grid]\n" "[page.grid]\nalignment = \"free\"\n" . TE.decodeUtf8
          src50 = longPara 30 <> longPara 30
      (_, without) <- layoutOk (free (masterStyle "")) src50 []
      (_, with) <- layoutOk (free (masterStyle (tallMaster "445pt"))) ("@master tall\n\n" <> src50) []
      map (length . snd) (pageLineIds without) @?= [29, 21]
      map (length . snd) (pageLineIds with) @?= [29, 21],
    testCase "root ADR 0712 I2: in the free alignment a master frame holds floor(((L - 1) * P + F) / P) lines per column" $ do
      let free = TE.encodeUtf8 . T.replace "[page.grid]\n" "[page.grid]\nalignment = \"free\"\n" . TE.decodeUtf8
          eqPitch = TE.encodeUtf8 . T.replace "width = \"120pt\"" "width = \"180pt\"" . T.replace "font-size = \"10pt\"" "font-size = \"15pt\"" . TE.decodeUtf8
      (_, pl10) <- layoutOk (free (masterStyle (tallMaster "145pt"))) ("@master tall\n\n" <> longPara 30) []
      map (length . snd) (pageLineIds pl10) @?= [9, 9, 7]
      (_, pl9) <- layoutOk (free (masterStyle (tallMaster "144.9999847412109375pt") <> "\n[composition]\nbalance-spreads = false\n")) ("@master tall\n\n" <> longPara 30) []
      map (length . snd) (pageLineIds pl9) @?= [8, 8, 7, 2]
      (_, plEq) <- layoutOk (eqPitch (free (masterStyle (tallMaster "150pt")))) ("@master tall\n\n" <> longPara 30) []
      map (length . snd) (pageLineIds plEq) @?= [10, 10, 5]
  ]
