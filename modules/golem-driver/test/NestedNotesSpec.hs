{- | Footnotes and sidenotes in the bodies of footnotes and sidenotes, at the
foot of the page and in the sidenote column of the PDF (root ADR 0875). The
links and the structure tree of the PDF are in InsideLinksSpec and
TaggedPdfSpec.
-}
module NestedNotesSpec (nestedNotesTests) where

import Control.Monad (forM, forM_)
import Data.ByteString qualified as BS
import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text qualified as T
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.Length (Sp (..))
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..))
import Golem.Typeset (PdfLayout (..), SetLine (..))
import Golem.Typeset.Flow.Types (PartLine (..), PlacedSidenote (..))
import Support
import Test.Tasty
import Test.Tasty.HUnit

lineText :: Line -> T.Text
lineText l = T.concat [bcText c | Box _ c <- lineItems l]

-- | The footnotes of each page with any, each the lines of its body that the page shows.
notesByPage :: PdfLayout -> [(Int, [[T.Text]])]
notesByPage pl =
  Map.toAscList (Map.fromListWith (flip (<>)) [(poNumber p, [take n (drop from (Map.findWithDefault [] k bodies))]) | p <- gridPages pl, (k, from, n) <- poFootnotes p])
  where
    bodies = Map.fromList [(k, map lineText ls) | sl <- Map.elems (plLines pl), (k, ls) <- slNotes sl]

-- | The parts of footnotes in the order they are set.
footTexts :: PdfLayout -> [T.Text]
footTexts pl = [T.concat ls | (_, ns) <- notesByPage pl, ls <- ns]

-- | The sidenotes as set: the page, the top and the text.
sideTexts :: PdfLayout -> [(Int, Sp, T.Text)]
sideTexts pl = [(n, psTop s, T.concat (map (lineText . ptLine) (psLines s))) | (n, ss) <- Map.toAscList (plSidenotes pl), s <- ss]

-- | The page of the first line that holds a text.
pageOf :: PdfLayout -> T.Text -> [Int]
pageOf pl t = take 1 [poNumber p | p <- gridPages pl, (_, SLine lid) <- poSlots p, Just sl <- [Map.lookup lid (plLines pl)], t `T.isInfixOf` lineText (slLine sl)]

layoutOf :: BS.ByteString -> T.Text -> IO PdfLayout
layoutOf style src = snd <$> layoutOk style src []

pageNumbered :: BS.ByteString
pageNumbered = "\n[notes]\nnumbering = \"page\"\n"

-- | horizontalStyle with pages of 6 lines, on which notes go on to the next page.
shortPage :: BS.ByteString
shortPage = replaceIn "lines = 30" "lines = 6" horizontalStyle

nestedNotesTests :: [TestTree]
nestedNotesTests =
  [ testCase "root ADR 0875 I1 I2: a footnote in a footnote goes after it, before the next footnote of the line" $ do
      pl <- layoutOf horizontalStyle "甲[note: 外[note: 中]の続き]乙[note: 次]。\n"
      footTexts pl @?= ["*1外*2の続き", "*2中", "*3次"],
    testCase "root ADR 0875 I1 I2: two footnotes in one, and three levels, are in the order of their marks" $ do
      pl <- layoutOf horizontalStyle "甲[note: 一[note: 二[note: 三]]と[note: 四]]乙[note: 五]。\n"
      footTexts pl @?= ["*1一*2と*4", "*2二*3", "*3三", "*4四", "*5五"],
    testCase "root ADR 0875 A1: the shapes that were G07120 build without an error" $ do
      let nested = "[note: 外[note: 中]]"
      forM_
        [ ("horizontal" :: String, horizontalStyle, "本文" <> nested <> "。\n"),
          ("vertical", pdfStyle, "本文" <> nested <> "。\n"),
          ("the header row of a table", horizontalStyle, "| 甲" <> nested <> " | 乙 |\n|---|---|\n| 一 | 二 |\n"),
          ("a cell of a table", horizontalStyle, "| 甲 | 乙 |\n|---|---|\n| 一" <> nested <> " | 二 |\n"),
          ("the caption of a table", horizontalStyle, "# 章\n\n@caption 表" <> nested <> "\n| 甲 |\n|---|\n| 一 |\n"),
          ("a heading", horizontalStyle, "# 見出し" <> nested <> "\n\n本文。\n"),
          ("a sidenote", sidenoteStyle, "本文[sidenote: 外[note: 中]]。\n"),
          ("a footnote in the list of the endnotes", horizontalStyle, "本文[endnote: 末" <> nested <> "]。\n")
        ]
        $ \(name, style, src) -> do
          (codes, pdf) <- buildMini fakeProvider True (withBodyFont style) src (bodyFontFiles style)
          assertEqual name [] codes
          assertBool name (isJust pdf),
    testCase "root ADR 0875 I1 I2: whatever the room, each body is whole and once, in the order of the marks" $ do
      -- 12 characters a line, 6 lines a page, one of them the separator: after k lines, a paragraph with an outer note of a lines, its inner one of b, and a second note
      shapes <- forM [(k, a, b) | k <- [0 .. 5], a <- [1 .. 5], b <- [1 .. 4]] $ \(k, a, b) -> do
        let outer = T.replicate (12 * (a - 1) + 2) "外"
            inner = T.replicate (12 * (b - 1) + 2) "中"
        pl <- layoutOf shortPage (fillers k <> "甲[note: " <> outer <> "[note: " <> inner <> "]]乙[note: 次]。\n")
        assertEqual (show (k, a, b)) ("*1" <> outer <> "*2" <> "*2" <> inner <> "*3次") (T.concat (footTexts pl))
        pure [[T.take 1 (T.dropWhile (`elem` ("*123" :: String)) (T.concat n)) | n <- ns] | (_, ns) <- notesByPage pl]
      -- the cases of the table of the ADR are among them
      assertBool "the inner note starts the next page" (any (\case ["外"] : ("中" : _) : _ -> True; _ -> False) shapes)
      assertBool "the outer note goes on, then the inner one" (any (\case ["外"] : ("外" : "中" : _) : _ -> True; _ -> False) shapes),
    testCase "root ADR 0875 I1: a footnote in a sidenote is at the foot of the page of the sidenote" $ do
      pl <- layoutOf sidenoteStyle (fillers 28 <> "甲[sidenote: 傍[note: 脚]]乙[note: 次]。\n")
      [(n, t) | (n, _, t) <- sideTexts pl] @?= [(n, "1傍*1") | n <- pageOf pl "甲"]
      notesByPage pl @?= [(n, [["*1脚"], ["*2次"]]) | n <- pageOf pl "甲"],
    testCase "root ADR 0875 I1 I3: a sidenote in a sidenote is right under it, before the next one of the line" $ do
      pl <- layoutOf sidenoteStyle "甲[sidenote: 外[sidenote: 中]]乙[sidenote: 次]。\n"
      -- one line of 8pt each, half a body pitch (7.5pt) apart
      let step = 8 * pt + Sp (unSp (15 * pt) `div` 2)
      sideTexts pl @?= [(1, 0, "1外2"), (1, step, "2中"), (1, 2 * step, "3次")],
    testCase "root ADR 0875 I3: the sidenotes of the page are pulled up for the inner one, which stays under" $ do
      pl <- layoutOf sidenoteStyle (fillers 29 <> "甲[sidenote: 外[sidenote: 中]]。\n")
      case sideTexts pl of
        [(p, a, "1外2"), (q, b, "2中")] -> do
          (p, q) @?= (1, 1)
          assertBool (show (a, b)) (a < b && a < 29 * 15 * pt)
        other -> assertFailure (show other),
    testCase "root ADR 0875 I3: an inner sidenote that does not fit is G07033, where the outer one alone fits" $ do
      let outer n x = "甲[sidenote: " <> T.replicate n "外" <> x <> "]。\n"
          fits src = either (const False) (const True) <$> layoutMini sidenoteStyle src []
      sizes <- mapM (\n -> (n,) <$> fits (outer n "")) [150, 157 .. 400]
      let most = maximum [n | (n, True) <- sizes]
      r <- layoutMini sidenoteStyle (outer (most - 1) "[sidenote: 中]") []
      either (map diagCode) (const []) r @?= [DiagnosticCode "G07033"],
    testCase "root ADR 0875: a sidenote in a footnote of a sidenote is still G07035" $ do
      r <- layoutMini sidenoteStyle "甲[sidenote: 外[note: 脚[sidenote: 中]]]。\n" []
      either (map diagCode) (const []) r @?= [DiagnosticCode "G07035"],
    testCase "root ADR 0875 I1 I4: the same nested note made twice by a function has four bodies of its own" $ do
      let f = "@inline\npub twice :: Inlines\ntwice = inline::note (inline::text \"outer\" ++ inline::note (inline::text \"inner\"))\n"
      (_, pl) <- layoutOk horizontalStyle "@import f.emet * as f\n\n甲[f.twice]乙[f.twice]。\n" [("f.emet", f)]
      footTexts pl @?= ["*1outer*2", "*2inner", "*3outer*4", "*4inner"]
      length (nub [k | sl <- Map.elems (plLines pl), (k, _) <- slNotes sl]) @?= 4,
    testCase "root ADR 0875: numbered per page, an inner mark on the next page takes a number of that page" $ do
      -- the first page has one line of text and four of notes: the outer note goes on to page 2 with the inner mark in its last line, and page 2 has a note of its own
      pl <- layoutOf (shortPage <> pageNumbered) ("甲[note: 先]乙[note: " <> T.replicate 54 "外" <> "[note: 中]]。\n\n丙[note: 次]。\n")
      case notesByPage pl of
        [(1, one), (2, [rest, inner, next])] -> do
          map (T.take 3 . T.concat) one @?= ["*1先", "*2外"]
          assertBool (show rest) ("外*1" `T.isSuffixOf` T.concat rest)
          (inner, next) @?= (["*1中"], ["*2次"])
        other -> assertFailure (show other),
    testCase "root ADR 0875: numbered per page, the marks in a sidenote count with those of the page" $ do
      pl <- layoutOf (sidenoteStyle <> pageNumbered) "甲[note: 一]乙[sidenote: 傍[note: 二[note: 三]][sidenote: 中]]丙[note: 四]。\n"
      footTexts pl @?= ["*1一", "*2二*3", "*3三", "*4四"]
      [t | (_, _, t) <- sideTexts pl] @?= ["1傍*22", "2中"],
    testCase "root ADR 0875: an index mark in an inner note is of the page of the outermost mark" $ do
      let mark = "[index reading=ご: 語]"
          marked style note = do
            pl <- layoutOf style ("前\n\n@page-break\n\n甲" <> note <> "。\n")
            [poNumber p | p <- gridPages pl, _ <- poMarks p] @?= pageOf pl "甲"
      marked horizontalStyle ("[note: 外[note: 中[note: 奥" <> mark <> "]]]")
      marked sidenoteStyle ("[sidenote: 外[sidenote: 中" <> mark <> "]]")
      marked sidenoteStyle ("[sidenote: 外[note: 中" <> mark <> "]]")
      -- the notes of a caption too
      pl <- layoutOf horizontalStyle ("# 章\n\n@caption 表[note: 外[note: 中" <> mark <> "]]\n| 甲 |\n|---|\n| 一 |\n")
      [poNumber p | p <- gridPages pl, _ <- poMarks p] @?= [1]
  ]
