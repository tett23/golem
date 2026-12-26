-- | Pictures of TikZ in the lines (root ADR 0786): where they stand, the lines they take, and what each output writes.
module InlineTikzSpec (inlineTikzTests) where

import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (nub, sort)
import Data.Maybe (listToMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), Severity (..))
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | 20 characters of 10pt a line and 16pt from a line to the next, with a font for the formulas when it is asked for.
styleOf :: Bool -> Bool -> BS.ByteString
styleOf vertical mathFont =
  TE.encodeUtf8 . T.unlines $
    [ "[page]",
      "size = \"A5\"",
      "binding = \"" <> (if vertical then "right" else "left") <> "\"",
      "writing-mode = \"" <> (if vertical then "vertical" else "horizontal") <> "\"",
      "",
      "[page.grid]",
      "font-size = \"10pt\"",
      "characters = 20",
      "lines = 15",
      "line-pitch = \"16pt\"",
      "columns = 1",
      "position = { top = \"18mm\", gutter = \"15mm\" }",
      "",
      "[fonts.body]",
      "ja = \"fonts/ja.otf\"",
      "latin = \"fonts/latin.otf\"",
      ""
    ]
      <> (if mathFont then ["[fonts.math]", "latin = \"fonts/math.otf\"", ""] else [])

fontFiles :: IO [(FilePath, BS.ByteString)]
fontFiles =
  traverse
    (\(to, from) -> (to,) <$> BS.readFile ("../../samples/math/fonts/" <> from))
    [("fonts/ja.otf", "NotoSerifJP-Regular.otf"), ("fonts/latin.otf", "SourceSerif4-Regular.otf"), ("fonts/math.otf", "STIX2Math.otf")]

built :: [Target] -> BS.ByteString -> T.Text -> (BuildOptions -> BuildOptions) -> IO Notified
built targets style src opts = do
  fonts <- fontFiles
  buildNotifiedWith
    realProvider
    ([("manifest.toml", TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf", "html", "epub", "text", "markdown"]})), ("style.toml", style), ("a.gm", TE.encodeUtf8 src)] <> fonts)
    (\o -> opts o {optTargets = Just targets})

codeOf :: Diagnostic -> T.Text
codeOf d = case diagCode d of DiagnosticCode c -> c

-- | The codes of what a build says, without its notices.
codesIn :: Notified -> [T.Text]
codesIn n = [codeOf d | d <- nDiagnostics n, diagSeverity d /= Notice]

outputs :: T.Text -> Notified -> [BS.ByteString]
outputs suffix n = [bytes | (path, bytes) <- nOutputs n, suffix `T.isSuffixOf` T.pack path]

pdfOf :: Bool -> Bool -> T.Text -> IO BS.ByteString
pdfOf vertical mathFont src = do
  n <- built [TargetPdf] (styleOf vertical mathFont) src id
  codesIn n @?= []
  maybe (assertFailure "no PDF") pure (listToMaybe (outputs ".pdf" n))

-- | The operators of the first page, each with its operands.
operators :: BS.ByteString -> IO [(BS.ByteString, [Double])]
operators pdf = concatMap ops . take 1 . filter (" Tf" `BS.isInfixOf`) <$> inflateAll pdf
  where
    ops = go [] False [] . BC.words
    go _ _ _ [] = []
    go args hidden saved (w : ws) = case number w of
      Just x -> go (x : args) hidden saved ws
      Nothing | "/" `BS.isPrefixOf` w || "<" `BS.isPrefixOf` w -> go args hidden saved ws
      Nothing ->
        let (hidden', saved') = case (w, args, saved) of
              ("q", _, _) -> (hidden, hidden : saved)
              ("Q", _, was : rest) -> (was, rest)
              ("Tr", [mode], _) -> (mode == 3, saved)
              _ -> (hidden, saved)
            visible = not (w == "Tm" && hidden)
         in [(w, reverse args) | visible] <> go [] hidden' saved' ws
    number w = case reads (T.unpack (padded (TE.decodeUtf8Lenient w))) of
      [(x, "")] -> Just x
      _ -> Nothing
    padded t
      | Just r <- T.stripPrefix "-" t = "-" <> padded r
      | "." `T.isPrefixOf` t = "0" <> t
      | otherwise = t

{- | How far the glyphs and the points of the paths are from the baseline of
the first glyph, across the line: up in a horizontal line. In a vertical line
the glyphs stand on the middle of the column, and the points are moved by the
turn of the picture; the distances are to the right.
-}
across :: Bool -> BS.ByteString -> IO ([Double], [Double])
across vertical pdf = do
  ops <- operators pdf
  let origin = listToMaybe [if vertical then x else y | ("Tm", [_, _, _, _, x, y]) <- ops]
      walk _ [] = ([], [])
      walk cm (op : rest) = case op of
        ("cm", [0, -1, 1, 0, x, _]) -> walk (Just x) rest
        ("Tm", [_, _, _, _, x, y]) -> glyph (place cm x y) (walk cm rest)
        (o, [x, y]) | o `elem` ["m", "l"] -> point (place cm x y) (walk cm rest)
        (o, xs@[_, _, _, _, _, _]) | o == "c" -> point (place cm (xs !! 4) (xs !! 5)) (walk cm rest)
        _ -> walk cm rest
      -- a turn of the picture moves its y to the x of the page
      place cm x y = case cm of
        Just at | vertical -> at + y
        _ -> if vertical then x else y
      glyph v (gs, ps) = (v : gs, ps)
      point v (gs, ps) = (gs, v : ps)
      (glyphs, points) = walk Nothing ops
  o <- maybe (assertFailure "no glyph") pure origin
  pure (map (subtract o) glyphs, map (subtract o) points)

near :: String -> Double -> Double -> Assertion
near what want got = assertBool (what <> ": expected " <> show want <> " but got " <> show got) (abs (want - got) < 0.01)

picture :: T.Text -> T.Text
picture tex = "[math alt=\"line\": " <> tex <> "]"

-- | The grid lines of the lines of the first page.
slotsOf :: Bool -> T.Text -> IO [Int]
slotsOf vertical src = do
  fonts <- fontFiles
  layoutMiniFonts realProvider miniManifest (styleOf vertical True) src fonts >>= \case
    Left ds -> assertFailure (show ds)
    Right (_, pl) -> pure (concat [[slot | (slot, SLine _) <- poSlots p] | p <- take 1 (gridPages pl)])

inlineTikzTests :: TestTree
inlineTikzTests =
  testGroup
    "pictures of TikZ in the lines (root ADR 0786)"
    [ testCase "root ADR 0786 I5: put the baseline of a picture on the line" $
        mapM_ baselineIn [False, True],
      testCase "root ADR 0786 I5: an arrow of a vertical line points down" $ do
        pdf <- pdfOf True True ("字" <> picture "\\tikz \\fill (0,0) rectangle (20pt,1pt);" <> "\n")
        ops <- operators pdf
        -- the x of the picture goes down the page
        [m | ("cm", m@[0, -1, 1, 0, _, _]) <- ops] /= [] @? "the picture is turned a quarter clockwise",
      testCase "root ADR 0786 I6, I7, I8: give a tall picture grid lines" $ do
        let tall h = "前の行の文\n\n図" <> picture ("\\tikz \\fill (0,0) rectangle (5pt," <> h <> "pt);") <> "の行\n\n後の行の文\n"
        mapM_
          ( \vertical -> do
              slotsOf vertical (tall "16") >>= (@?= [0, 1, 2])
              -- the empty line that the tall line takes is a line too
              slotsOf vertical (tall "16.00002") >>= (@?= [0, 1, 2, 3])
              n <- built [TargetPdf] (styleOf vertical True) (tall "16.00002") id
              map diagCode (nDiagnostics n) @?= []
          )
          [False, True],
      testCase "root ADR 0786 I7: a picture stays in the grid lines its line takes" $
        mapM_
          ( \h -> do
              pdf <- pdfOf False True ("前\n\n図" <> picture ("\\tikz \\fill (0,0) rectangle (5pt," <> h <> "pt);") <> "\n\n後\n")
              ops <- operators pdf
              let ys = [y | ("Tm", [_, _, _, _, _, y]) <- ops]
                  ps = [y | (o, [_, y]) <- ops, o `elem` ["m", "l"]]
              case ys of
                -- the grid lines before and after end 4.2pt below their baselines and 11.8pt above
                [before, _, below] -> do
                  assertBool ("above: " <> show (before, maximum ps)) (maximum ps <= before - 4.2 + 0.01)
                  assertBool ("below: " <> show (below, minimum ps)) (minimum ps >= below + 11.8 - 0.01)
                _ -> assertFailure (show ys)
          )
          ["17", "30", "40", "60"],
      testCase "root ADR 0786 I8: a heading, a cell and a note take no more lines, and say nothing" $ do
        let tall = picture "\\tikz \\fill (0,0) rectangle (5pt,40pt);"
            says src = built [TargetPdf] (styleOf False True) src id >>= \n -> [codeOf d | d <- nDiagnostics n, T.isPrefixOf "G088" (codeOf d)] @?= []
        says ("# 見出し" <> tall <> "\n\n本文\n")
        says ("| 甲" <> tall <> " | 乙 |\n| - | - |\n| 丙 | 丁 |\n")
        says ("本文[note: 注" <> tall <> "]\n")
        plain <- slotsOf False "# 見出し\n\n本文\n"
        slotsOf False ("# 見出し" <> tall <> "\n\n本文\n") >>= (@?= plain),
      testCase "root ADR 0786 I8: a picture wider than the line is G08802" $ do
        n <- built [TargetPdf] (styleOf False True) (picture "\\tikz \\fill (0,0) rectangle (300pt,5pt);" <> "\n") id
        [diagMessage d | d <- nDiagnostics n, codeOf d == "G08802"] @?= ["図が版面の幅または段落の行幅を超えています"]
        filter (== "G08803") (codesIn n) @?= [],
      testCase "root ADR 0786 I9: tag an inline picture as a Figure" $ do
        pdf <- pdfOf False True ("# 見出し" <> picture "\\tikz \\fill (0,0) circle (3pt);" <> "\n\n本文" <> picture "\\tikz{\\node {字 $x$};}" <> "の後\n\n空" <> "[math alt=\"\": \\tikz \\fill (0,0) circle (3pt);]\n")
        let ls = pdfStructureLines pdf
            parentOf i = listToMaybe [t | (d, ElementLine t) <- reverse (take i ls), d == fst (ls !! i) - 1]
            figures = [(t, parentOf i) | (i, (_, ElementLine t)) <- zip [0 ..] ls, "Figure" `T.isPrefixOf` t]
        map (fmap (T.takeWhile (/= ' ')) . snd) figures @?= [Just "H1", Just "P", Just "P"]
        map (T.isInfixOf "line" . fst) figures @?= [True, True, False]
        map (T.isInfixOf "BBox" . fst) figures @?= [True, True, True]
        [t | (_, ElementLine t) <- ls, "Formula" `T.isPrefixOf` t] @?= []
        -- the outline of the heading has the words of the picture
        let title = BS.concat (map hex (BS.unpack (TE.encodeUtf16BE "見出しline")))
        assertBool "the outline" (T.toLower (TE.decodeUtf8Lenient title) `T.isInfixOf` T.toLower (TE.decodeUtf8Lenient pdf)),
      testCase "root ADR 0786 I10: write an inline picture as an image" $ do
        let src = "# 見出し" <> picture "\\tikz \\fill (0,0) rectangle (5pt,5pt);" <> "\n\n本文" <> "[math alt=\"a \\\"b\\\"\": \\tikz[baseline=1pt] \\fill (0,0) rectangle (5pt,5pt);]" <> "の後\n"
            decoded = map TE.decodeUtf8Lenient
        h <- built [TargetHtml, TargetEpub, TargetText, TargetMarkdown] (styleOf False True) src id
        codesIn h @?= []
        page <- maybe (assertFailure "no page") pure (listToMaybe [t | t <- decoded (outputs ".html" h), "本文" `T.isInfixOf` t])
        T.count "<img " page @?= 2
        assertBool (T.unpack page) ("alt=\"line\" style=\"height: 0.5em; vertical-align: 0em\"" `T.isInfixOf` page)
        assertBool (T.unpack page) ("alt=\"a &quot;b&quot;\" style=\"height: 0.5em; vertical-align: -0.1em\"" `T.isInfixOf` page)
        assertBool "title" ("<title>見出しline</title>" `T.isInfixOf` page)
        assertBool "images" (not (null (outputs ".svg" h)))
        let texts = decoded (outputs ".txt" h)
        assertBool (show texts) (any ("本文a \"b\"の後" `T.isInfixOf`) texts && any ("見出しline" `T.isInfixOf`) texts)
        let mds = decoded (outputs ".md" h)
        assertBool (show mds) (any ("![line](" `T.isInfixOf`) mds && any (T.isInfixOf ".svg)の後") mds)
        -- the pages of a vertical book have the picture turned
        v <- built [TargetHtml] (styleOf True True) src id
        vpage <- maybe (assertFailure "no page") pure (listToMaybe [t | t <- decoded (outputs ".html" v), "本文" `T.isInfixOf` t])
        assertBool (T.unpack vpage) ("alt=\"line\" style=\"width: 0.5em; vertical-align: -0.05em\"" `T.isInfixOf` vpage)
        assertBool "turned" (any ("rotate(90)" `T.isInfixOf`) (decoded (outputs ".svg" v))),
      testCase "root ADR 0786 I10: draw a picture in every block that holds lines" $ do
        let p = picture "\\tikz \\fill (0,0) rectangle (5pt,5pt);"
            style = styleOf False True <> "\n[paragraph-styles.proof]\nindent = \"1zw\"\n\n[theorems.proof]\nname = \"Proof\"\nnumbered = false\nqed = true\n"
        mapM_
          ( \(what, src) -> do
              n <- built [TargetPdf, TargetHtml] style src id
              (what, codesIn n) @?= (what :: String, [])
              (what, sum (map (T.count "<img " . TE.decodeUtf8Lenient) (outputs ".html" n))) @?= (what, 1)
              pdf <- maybe (assertFailure "no PDF") pure (listToMaybe (outputs ".pdf" n))
              -- two corners of the rectangle in a row, 5pt apart
              ops <- operators pdf
              let xs = [x | (o, [x, _]) <- ops, o `elem` ["m", "l"]]
              assertBool (what <> " in the PDF: " <> show xs) (or [abs (abs (x - y) - 5) < 0.01 | (x, y) <- zip xs (drop 1 xs)])
          )
          [ ("a paragraph", "字" <> p <> "字\n"),
            ("a quote", "> 字" <> p <> "字\n"),
            ("a proof", "@style proof\n字" <> p <> "字\n"),
            ("a list", "- 字" <> p <> "字\n"),
            ("a definition", "= 語\n  字" <> p <> "字\n"),
            ("a cell", "| 甲 | 乙 |\n| - | - |\n| 字" <> p <> " | 丁 |\n"),
            ("a note", "本文[note: 注" <> p <> "]\n")
          ],
      testCase "root ADR 0403, root ADR 0642: the figure colour leaves the colours of TikZ" $ do
        -- a black picture in a line and one of a fence, with [figures] color and without it
        let src = "# 章\n\n字" <> picture "\\tikz \\fill (0,0) rectangle (5pt,5pt);" <> "字\n\n@math\n```tikz alt=\"図\"\n\\draw (0,0) -- (1,0);\n```\n"
            plain = styleOf False True
            coloured = plain <> "\n[figures]\ncolor = \"accent\"\n\n[color.swatches.accent]\ncmyk = [0, 100, 100, 0]\n"
        [a, b] <- mapM (\style -> built [TargetPdf, TargetHtml, TargetEpub, TargetMarkdown] style src id) [plain, coloured]
        map codesIn [a, b] @?= [[], []]
        length (nub (outputs ".svg" a)) @?= 2
        sort (outputs ".svg" b) @?= sort (outputs ".svg" a)
        [p, q] <- mapM (maybe (assertFailure "no PDF") operators . listToMaybe . outputs ".pdf") [a, b]
        q @?= p,
      testCase "root ADR 0787 A2: a caption= holds a picture and a link" $ do
        let src =
              "# 章\n\n@math\n```tikz alt=\"図\" caption=\"矢印 [math alt=\\\"右向き\\\": \\tikz \\draw (0,0) -- (0.3,0);] と [link \\\"https://example.com/a\\\": 例]\"\n\\draw (0,0) -- (1,0);\n```\n"
        pdf <- pdfOf False False src
        let elements = [t | (_, ElementLine t) <- pdfStructureLines pdf]
        map (T.isInfixOf "右向き") (filter ("Figure" `T.isPrefixOf`) elements) @?= [False, True]
        length (filter ("Link" `T.isPrefixOf`) elements) @?= 1
        inside <- BS.concat . (pdf :) <$> inflateAll pdf
        assertBool "the link of the PDF" ("https://example.com/a" `BS.isInfixOf` inside)
        n <- built [TargetHtml] (styleOf False False) src id
        codesIn n @?= []
        let html = BS.concat (outputs ".html" n)
        assertBool "the picture of the HTML" ("alt=\"右向き\"" `T.isInfixOf` TE.decodeUtf8 html)
        assertBool "the link of the HTML" ("href=\"https://example.com/a\"" `BS.isInfixOf` html),
      testCase "root ADR 0786 I13: set a picture without a math font" $ do
        let run src check = codesIn <$> built [TargetPdf, TargetHtml] (styleOf False False) src (\o -> o {optCheckOnly = check})
        mapM_
          ( \check -> do
              run (picture "\\tikz \\draw (0,0) -- (1,0);" <> "\n") check >>= (@?= [])
              run (picture "\\tikz \\node {字 a};" <> "\n") check >>= (@?= [])
              run (picture "\\tikz \\node {$x$};" <> "\n") check >>= (@?= ["G08800"]) . nub
          )
          [True, False],
      testCase "root ADR 0786 I3: the errors of the source of a picture are where they are written" $ do
        let src = "字" <> picture "\\tikz[baseline=(Y.base)]{\\node (X) {A};}" <> "\n"
        n <- built [TargetPdf] (styleOf False True) src id
        sort (codesIn n) @?= ["G08817"]
        n' <- built [TargetHtml] (styleOf False True) ("字" <> picture "\\tikz \\drow (0,0);" <> "\n") id
        codesIn n' @?= ["G08811"],
      testCase "root ADR 0786 I3: an empty picture is no error" $ do
        n <- built [TargetPdf, TargetHtml, TargetEpub] (styleOf False True) ("空" <> picture "\\tikz{}" <> "の図\n") id
        codesIn n @?= []
    ]
  where
    hex b = BS.pack [digit (b `div` 16), digit (b `mod` 16)]
    digit x = if x < 10 then 48 + x else 55 + x
    baselineIn vertical = do
      let line = if vertical then -3 else 0
          distances src = pdfOf vertical True ("字" <> picture src <> "\n") >>= across vertical
          box src = (\(_, ps) -> (minimum ps, maximum ps)) <$> distances src
      (b0, t0) <- box "\\tikz \\fill (0,0) rectangle (10pt,8pt);"
      near "no baseline, bottom" line b0
      near "no baseline, top" (line + 8) t0
      (b1, t1) <- box "\\tikz[baseline=0pt] \\fill (0,0) circle (3pt);"
      near "the middle of a circle at 0" line ((b1 + t1) / 2)
      (b2, _) <- box "\\tikz[scale=2, baseline=1pt] \\fill (0,0) rectangle (10pt,8pt);"
      near "scale does not move the baseline" (line - 1) b2
      (b3, _) <- box "\\tikz[baseline=-20pt] \\fill (0,0) rectangle (10pt,8pt);"
      near "a baseline below the picture" (line + 20) b3
      (gs, _) <- distances "\\tikz[baseline=(X.base)]{\\node[draw] at (3,2) (X) {字};}"
      mapM_ (near "the text of a node" line) (drop 1 gs)
      (cd, _) <- distances "\\begin{tikzcd} A \\arrow[r] & B \\end{tikzcd}"
      length cd @?= 3
      mapM_ (near "the cells of tikz-cd" line) (drop 1 cd)
