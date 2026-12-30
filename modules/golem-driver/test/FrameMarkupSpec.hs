-- | The markup of the frames of master pages, with the folio and the running head in it (root ADR 0809).
module FrameMarkupSpec (frameMarkupTests) where

import Control.Monad (forM, forM_)
import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import FramesSpec (bodyLines, frameDef)
import Golem.Assemble (Book (..))
import Golem.Assemble.Plain (inlineText)
import Golem.Driver
import Golem.Evaluate (evaluateProjectWithCache)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Layout.Paginate (PageOutAt (..))
import Golem.LayoutSpec (PageGeometry (..), Rect (..), pageGeometry)
import Golem.Length (Sp, Unit (..), toSp)
import Golem.Pdf qualified as P
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.Typeset (PdfInput (..), PdfLayout (..), PlacedFrame (..), SetLine (..), hiddenFolios, layoutPdf, runningHeads)
import Support
import System.Directory (createDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | Pages of five lines with the frame header, of a rectangle that holds a line, and master pages.
styleOf :: Text -> [Text] -> BS.ByteString
styleOf header masters =
  replaceIn "lines = 30" "lines = 5" horizontalStyle
    <> frameDef "header" (rectangle <> header <> "\n")
    <> TE.encodeUtf8 (T.unlines masters)

rectangle :: Text
rectangle = "x = \"40pt\"\ny = \"15pt\"\nwidth = \"300pt\"\nheight = \"15pt\"\n"

-- | The master page body that puts the frame header, with other keys.
body :: [Text] -> [Text]
body keys = "[masters.body]" : "frames = [\"header\"]" : keys

-- | Both kept in the frame: the title at the head and the folio of a format.
inFrame :: Text -> Text -> [Text]
inFrame format content =
  [ "folio = { position = \"frame\", format = \"" <> format <> "\" }",
    "running-head = { position = \"frame\", " <> content <> " }"
  ]

markup :: Text -> Text
markup t = "markup = \"" <> t <> "\""

shortHead :: Text
shortHead = "content = \"heading.1.short\""

-- | What evaluating a project says: the codes and the messages of its errors.
errorsOf :: BS.ByteString -> [(FilePath, Text)] -> IO [(Text, Text)]
errorsOf style sources = withProject miniManifest style sources $ \_ ev ->
  pure [(c, diagMessage d) | d <- either pfDiagnostics evDiagnostics ev, isError d, let DiagnosticCode c = diagCode d]

codesIn :: BS.ByteString -> [(FilePath, Text)] -> IO [Text]
codesIn style sources = map fst <$> errorsOf style sources

withProject :: BS.ByteString -> BS.ByteString -> [(FilePath, Text)] -> (FilePath -> Either ProjectFailure Evaluated -> IO a) -> IO a
withProject manifest style sources act = withSystemTempDirectory "golem-frame-markup" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") manifest
  BS.writeFile (tmp </> "style.toml") style
  writeTexts tmp sources
  createDirectory (tmp </> "images")
  tinyImage >>= mapM_ (\(path, bytes) -> BS.writeFile (tmp </> path) bytes)
  evaluateProject Dev tmp >>= act tmp

-- | A project laid out with the fake fonts, with crop marks or none.
laid :: Maybe P.MarkStyle -> BS.ByteString -> BS.ByteString -> [(FilePath, Text)] -> IO (PdfInput, PageGeometry, PdfLayout)
laid marks manifest style sources = withProject manifest style sources $ \tmp -> \case
  Left f -> assertFailure (show (pfDiagnostics f))
  Right e -> case (evBook e, pageGeometry (FileId 0) (isJust marks) (evStyle e)) of
    _ | errs@(_ : _) <- filter isError (evDiagnostics e) -> assertFailure (show errs)
    (Just book, Right geom) -> do
      let inp = PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty marks (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) (fst (runningVars e)) (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e) (manuscriptPaths e) Nothing
      layoutPdf inp geom fakeFonts >>= either (assertFailure . show) (pure . (inp,geom,))
    (_, Left ds) -> assertFailure (show ds)
    (Nothing, _) -> assertFailure "no book"

layoutOf :: BS.ByteString -> Text -> IO PdfLayout
layoutOf style source = (\(_, _, pl) -> pl) <$> laid Nothing miniManifest style [("a.gm", source)]

-- | The lines of the frame header on each page.
headerLines :: PdfLayout -> Map.Map Int [(Rect, SetLine)]
headerLines pl = Map.map (\fs -> concat [pfrLines f | f <- fs, pfrName f == "header"]) (plFrames pl)

headerTexts :: PdfLayout -> Map.Map Int [Text]
headerTexts = Map.map (map (setLineText . snd)) . headerLines

-- | What a line of a frame is made of: where it starts, and each box and space with its width.
composed :: PdfLayout -> Map.Map Int [(Rect, Sp, [(Sp, Text)])]
composed = Map.map (map (\(r, sl) -> (r, slIndent sl, [p | i <- lineItems (slLine sl), p <- piece i]))) . headerLines
  where
    piece = \case
      Box w c -> [(w, bcText c)]
      Glue {itemWidth = w} -> [(w, "") | w /= 0]
      _ -> []

-- | The style with pages that hold a chapter.
longer :: BS.ByteString -> BS.ByteString
longer = replaceIn "lines = 5" "lines = 30"

-- | A text without its spaces, which a line has as glue.
solid :: Text -> Text
solid = T.filter (`notElem` [' ', '\x3000'])

-- | A heading and enough paragraphs for some pages.
titled :: Text -> Text
titled title = "# " <> title <> "\n" <> T.concat (replicate 14 "\n本文の段落。\n")

-- | The style of a book whose headings start on an odd page.
recto :: Text
recto = "\n[headings.1]\npage-break = \"recto\"\n"

frameMarkupTests :: [TestTree]
frameMarkupTests =
  [ testCase "root ADR 0809 I1, A4: keep books without markup" $ do
      pl <- layoutOf (styleOf "text = \"[folio][aki 1zw][running-head]\"" (body [])) "本文。\n"
      headerTexts pl @?= Map.fromList [(1, ["[folio][aki1zw][running-head]"])],
    testCase "root ADR 0809 I2: keep the pages of the body" $ do
      let source = titled "題"
          with keys masters = layoutOf (styleOf keys masters) source
      plain <- with "" (body [])
      forM_ ["", "[folio]", "[folio][aki 1zw][running-head]", T.replicate 28 "字" <> "[running-head][folio]", T.replicate 200 "字" <> "[running-head][folio]"] $ \t -> do
        let commands = [k | (c, k) <- zip ["[folio]", "[running-head]"] (inFrame "{n}" shortHead), c `T.isInfixOf` t]
        pl <- with (markup t) (body commands)
        show (plPages pl) @?= show (plPages plain)
        bodyLines pl @?= bodyLines plain,
    testCase "root ADR 0809 I2: an empty markup sets no paragraph" $ do
      pl <- layoutOf (styleOf (markup "") (body [])) "本文。\n"
      headerTexts pl @?= Map.fromList [(1, [])],
    testCase "root ADR 0809 I3: write the folio of the page" $
      forM_ ["{ style = \"lower-roman\" }", "{ style = \"arabic\", start = 5 }", "{ style = \"kanji\" }"] $ \numbering ->
        forM_ ["{n}", "- {n} -", "{n:kanji}", "第{n:upper-roman}頁", ""] $ \format -> do
          let manifest = chaptersOf ["{ file = \"a.gm\", page-numbering = " <> numbering <> " }"]
              source = [("a.gm", titled "題")]
          (_, _, pl) <- laid Nothing manifest (styleOf (markup "[folio]") (body ["folio = { position = \"frame\", format = \"" <> format <> "\" }"])) source
          (inp, geom, placed) <- laid Nothing manifest (styleOf "" (body ["folio = { position = \"bottom-center\", format = \"" <> format <> "\" }"])) source
          Map.map (solid . T.concat) (headerTexts pl) @?= Map.map solid (folioTexts inp geom placed),
    testCase "root ADR 0809 I3: a vertical frame writes a number without a notation in that of [numbers]" $ do
      let vertical = "writing-mode = \"vertical\"\nx = \"40pt\"\ny = \"15pt\"\nwidth = \"15pt\"\nheight = \"300pt\"\n"
          style keys format = replaceIn rectangle "" (styleOf (vertical <> keys) (body ["folio = { position = \"frame\", format = \"" <> format <> "\" }"]))
      pl <- layoutOf (style (markup "[folio]") "第{n}頁") (titled "題")
      take 3 (Map.elems (headerTexts pl)) @?= [["第一頁"], ["第二頁"], ["第三頁"]]
      written <- layoutOf (style (markup "[folio]") "{n:upper-roman}") (titled "題")
      take 3 (Map.elems (headerTexts written)) @?= [["I"], ["II"], ["III"]],
    testCase "root ADR 0809 I4: write the running head of the page" $ do
      let contents =
            ["title", "none", "heading.1.short", "heading.1.numbered", "heading.1.short.last", "heading.2.short"]
          formats =
            ["[\"{heading.1.short}　{heading.2.short?}\"]", "[\"{meta.title}\", \"{heading.1.number?} {heading.1.short}\"]", "[\"第\", \"{heading.2.short}\"]"]
          source = titled "一の[tcy: 12]と[upright: SM][ruby かんじ: 漢字]" <> "\n## 節の題\n" <> titled "二[strong: 強い]"
          numbered' = TE.encodeUtf8 "\n[headings.1]\nnumber = \"第{n}章\"\n"
      forM_ (["\"" <> c <> "\"" | c <- contents] <> formats) $ \content -> do
        (inp, geom, placed) <- laid Nothing miniManifest (styleOf "" (body ["running-head = { position = \"top-center\", content = " <> content <> " }"]) <> numbered') [("a.gm", source)]
        pl <- layoutOf (replaceIn "height = \"15pt\"" "height = \"30pt\"" (styleOf (markup "[running-head]") (body ["running-head = { position = \"frame\", content = " <> content <> " }"])) <> numbered') source
        Map.map (solid . T.concat) (headerTexts pl) @?= Map.map (solid . foldMap (foldMap inlineText)) (runningHeads inp geom placed),
    testCase "root ADR 0809 I4: a head of two lines is two lines, each in the character style around the command" $ do
      let two = "running-head = { position = \"frame\", content = [\"{meta.title}\", \"{heading.1.short}\"] }"
          tall = replaceIn "height = \"15pt\"" "height = \"30pt\""
          with t = composed <$> layoutOf (tall (styleOf (markup t) (body [two])) <> "\n[character-styles.large]\nsize = \"20pt\"\n") (titled "題")
      styled <- with "[style large: [running-head]]"
      plain <- with "[running-head]"
      map length (Map.elems styled) @?= map length (Map.elems plain)
      map length (take 1 (Map.elems plain)) @?= [2]
      forM_ (zip (concat (Map.elems styled)) (concat (Map.elems plain))) $ \((_, _, a), (_, _, b)) -> a @?= [(2 * w, t) | (w, t) <- b],
    testCase "root ADR 0809: a vertical frame keeps the tate-chu-yoko of a heading" $ do
      let vertical = "writing-mode = \"vertical\"\nx = \"40pt\"\ny = \"15pt\"\nwidth = \"15pt\"\nheight = \"300pt\"\n"
      pl <- layoutOf (replaceIn rectangle "" (styleOf (vertical <> markup "[running-head]") (body ["running-head = { position = \"frame\", " <> shortHead <> " }"]))) (titled "一[tcy: 12]")
      [ps | [(_, _, ps)] <- take 1 (Map.elems (composed pl))] @?= [[(toSp Pt 10, "一"), (toSp Pt 10, "12")]],
    testCase "root ADR 0809: a changed markup is read anew with the chapters of the cache" $
      withSystemTempDirectory "golem-frame-markup" $ \tmp -> do
        BS.writeFile (tmp </> "manifest.toml") miniManifest
        writeTexts tmp [("a.gm", titled "題")]
        let read' cache t = do
              BS.writeFile (tmp </> "style.toml") (styleOf (markup t) (body (inFrame "{n}" shortHead)))
              evaluateProjectWithCache cache (diskFiles tmp) Map.empty Dev tmp >>= \case
                Left f -> assertFailure (show (pfDiagnostics f))
                Right e -> do
                  [d | d <- evDiagnostics e, isError d] @?= []
                  maybe (assertFailure "no book") (pure . bookFrameMarkup) (evBook e)
            markups = ["[folio][running-head]", "[running-head][aki 1zw][folio]", "[folio][running-head]"]
        cached <- mapM (read' (Just (tmp </> "cache"))) markups
        anew <- mapM (read' Nothing) markups
        cached @?= anew
        assertBool "two markups" (take 1 cached /= take 1 (drop 1 cached)),
    testCase "root ADR 0809 I5: pair the slots with position frame" $ do
      let commands = [(f, h) | f <- [False, True], h <- [False, True]]
          positions = [Nothing, Just "top-outside", Just "frame"]
          key name content = maybe [] (\p -> [name <> " = { position = \"" <> p <> "\", " <> content <> " }"])
          text (f, h) = "字" <> (if f then "[folio]" else "") <> (if h then "[running-head]" else "")
          expected (f, h) pf ph =
            ["G03437" | (True, p) <- [(f, pf), (h, ph)], p /= Just "frame"]
              <> ["G03438" | (False, Just "frame") <- [(f, pf), (h, ph)]]
      forM_ [(c, pf, ph) | c <- commands, pf <- positions, ph <- positions] $ \(c, pf, ph) -> do
        let keys = key "folio" "format = \"{n}\"" pf <> key "running-head" "content = \"title\"" ph
            sides = ["markup = { even = \"\", odd = \"" <> text c <> "\" }", "markup = { even = \"" <> text c <> "\", odd = \"\" }", markup (text c)]
        forM_ sides $ \m -> do
          codes <- codesIn (styleOf m (body keys)) [("a.gm", "本文。\n")]
          assertEqual (show (m, keys)) (sort (expected c pf ph)) (sort codes)
        -- a child says what its parent does not
        inherited <- codesIn (styleOf (markup (text c)) (body keys <> ["[masters.child]", "based-on = \"body\""])) [("a.gm", "本文。\n")]
        assertEqual (show ("child" :: String, c, keys)) (sort (expected c pf ph)) (sort inherited)
      -- the pair may be of the parent and the child, but the parent is wrong alone
      alone <- errorsOf (styleOf (markup "[folio]") ["[masters.body]", "folio = { position = \"frame\", format = \"{n}\" }", "[masters.child]", "based-on = \"body\"", "frames = [\"header\"]"]) [("a.gm", "本文。\n")]
      [(c, "body" `T.isInfixOf` m) | (c, m) <- alone] @?= [("G03438", True)]
      childOnly <- errorsOf (styleOf (markup "[folio]") (body ["folio = { position = \"frame\", format = \"{n}\" }", "[masters.child]", "based-on = \"body\"", "folio = { position = \"top-center\", format = \"{n}\" }"])) [("a.gm", "本文。\n")]
      [(c, "child" `T.isInfixOf` m) | (c, m) <- childOnly] @?= [("G03437", True)]
      -- a child takes the running head alone away
      none <- codesIn (styleOf (markup "[folio][running-head]") (body (inFrame "{n}" shortHead) <> ["[masters.child]", "based-on = \"body\"", "running-head = { position = \"frame\", content = \"none\" }"])) [("a.gm", "本文。\n")]
      none @?= [],
    testCase "root ADR 0809 I6, I7: trim the ends beside an empty running head, as set in a centred frame" $ do
      let folio = "folio = { position = \"frame\", format = \"{n}\" }"
          noHead = "running-head = { position = \"frame\", content = \"none\" }"
          keysOf t = [folio | "[folio]" `T.isInfixOf` t] <> [noHead | "[running-head]" `T.isInfixOf` t]
          with t = composed <$> layoutOf (styleOf (markup t <> "\nparagraph-style = \"centred\"") (body (keysOf t)) <> "\n[paragraph-styles.centred]\nalign = \"center\"\n") "本文。\n"
      forM_
        [ ("[folio][aki 1zw][running-head]", "[folio]"),
          ("[aki 1zw][running-head][aki 1zw][folio]", "[folio]"),
          ("[style strong: [running-head][aki 1zw]][folio]", "[folio]"),
          ("[folio][aki 1zw][running-head][aki 1zw][folio]", "[folio][aki 1zw][aki 1zw][folio]"),
          ("[running-head][fill][folio]", "[fill][folio]")
        ]
        $ \(written, same) -> (,) <$> with written <*> with same >>= \(a, b) -> assertEqual (T.unpack written) b a
      forM_ ["[running-head]", "　[running-head] "] $ \t -> with t >>= (@?= Map.fromList [(1, [])])
      kept <- with "[aki 2zw][folio]"
      [ps | [(_, _, ps)] <- Map.elems kept] @?= [[(toSp Pt 20, ""), (toSp Pt 5, "1")]]
      filled <- with "[running-head][fill][folio]"
      -- the number at the end of the line of 300pt
      [sum (map fst ps) | [(_, _, ps)] <- Map.elems filled] @?= [toSp Pt 5],
    testCase "root ADR 0809 I8: leave blank pages without folios" $ do
      let source = [("a.gm", "# 一\n\n本文。\n\n# 二\n\n本文。\n")]
      with <- laid Nothing miniManifest (longer (styleOf (markup "字[folio]") (body ["folio = { position = \"frame\", format = \"{n}\" }"])) <> TE.encodeUtf8 recto) source
      without <- laid Nothing miniManifest (longer (styleOf (markup "字") (body [])) <> TE.encodeUtf8 recto) source
      let blankOf (_, _, pl) = [poNumber p | p <- plPages pl, poBlank p]
          textsOf (_, _, pl) = headerTexts pl
      blankOf with @?= [2]
      textsOf with @?= Map.fromList [(1, ["字1"]), (2, []), (3, ["字3"])]
      textsOf without @?= Map.fromList [(1, ["字"]), (2, ["字"]), (3, ["字"])],
    testCase "root ADR 0809 I9: keep the reflowable outputs" $ do
      let outputs style = withSystemTempDirectory "golem-frame-markup" $ \tmp -> do
            BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["html", "epub", "text"]}))
            BS.writeFile (tmp </> "style.toml") style
            writeTexts tmp [("a.gm", titled "題")]
            r <- build (defaultOptions tmp) {optFonts = fakeProvider}
            [d | d <- brDiagnostics r, isError d] @?= []
            forM (sort (brWritten r)) $ \p -> (drop (length tmp) p,) <$> BS.readFile p
      plain <- outputs (styleOf "" (body []))
      assertBool "three outputs" (length plain >= 3)
      marked <- outputs (styleOf (markup "[style strong: [folio]][strong: 字][running-head]") (body (inFrame "{n}" shortHead)))
      map fst marked @?= map fst plain
      forM_ (zip plain marked) $ \((p, a), (_, b)) -> assertBool p (a == b),
    testCase "root ADR 0809 I10: reject the slots in manuscripts" $
      forM_ ["folio", "running-head"] $ \name ->
        forM_
          [ \c -> "段落の" <> c <> "\n",
            \c -> "# 見出しの" <> c <> "\n",
            \c -> "@frame header\n:::\n枠の" <> c <> "\n:::\n",
            \c -> "@set content\n:::\n変数の" <> c <> "\n:::\n"
          ]
          $ \source -> do
            found <- errorsOf (styleOf "" []) [("a.gm", source ("[" <> name <> "]"))]
            map fst found @?= ["G02022"]
            assertBool (show found) (all (("markup" `T.isInfixOf`) . snd) found),
    testCase "root ADR 0809 I11: put hidden folios on pages without folios" $ do
      let hiddenOn style source = do
            (inp, _, pl) <- laid (Just P.Western) miniManifest (style <> "\n[hidden-folio]\nenabled = true\n") [("a.gm", source)]
            case pageGeometry (FileId 0) True (piStyle inp) of
              Left ds -> assertFailure (show ds)
              Right geom -> pure (Map.keys (hiddenFolios inp geom pl), Map.keys (Map.filter (T.any (`elem` ['0' .. '9']) . T.concat) (headerTexts pl)), Map.keys (Map.fromList [(poNumber p, ()) | p <- plPages pl]))
          folio = body ["folio = { position = \"frame\", format = \"{n}\" }"]
      hiddenOn (longer (styleOf (markup "[folio]") folio) <> TE.encodeUtf8 recto) "# 一\n\n本文。\n\n# 二\n\n本文。\n" >>= (@?= ([2], [1, 3], [1, 2, 3]))
      (hidden, shown, pages) <- hiddenOn (styleOf "markup = { even = \"\", odd = \"[folio]\" }" folio) (titled "題")
      shown @?= filter odd pages
      hidden @?= filter even pages
      -- the frames of a page that a figure covers are not drawn, and its folio is not either
      (hidden'', _, _) <- hiddenOn (figStyle (longer (styleOf (markup "[folio]") folio))) "本文。\n\n@figure images/tiny.jpg alt=\"図\" extent=trim\n  題。\n\n本文。\n"
      hidden'' @?= [2]
      -- the pages that the text of a linked frame adds have the folio of their master page
      (hidden', shown', pages') <-
        hiddenOn
          (styleOf (markup "[folio]") folio <> frameDef "a" "x = \"40pt\"\ny = \"60pt\"\nwidth = \"100pt\"\nheight = \"15pt\"\n" <> frameDef "b" "x = \"40pt\"\ny = \"60pt\"\nwidth = \"100pt\"\nheight = \"15pt\"\n" <> "\n[frame-links.a]\nnext = \"b\"\npage-offset = 1\n")
          "本文。\n\n@frame a\n:::\n一二三四五六七八九十一二三四五\n:::\n"
      (hidden', shown', pages') @?= ([], [1, 2], [1, 2]),
    testCase "root ADR 0809: what the markup does not take" $ do
      forM_ ["[ref-page a]", "[note: 注]", "[math: x]", "[br]", "[hide: 字]", "[index: 語]", "[link \\\"https://example.com/\\\": 字]", "[= 1]", "字\\n\\n字", "[book.name]", "[ruby よみ: [folio]]", "[tcy: [folio]]", "[folio 1]", "[style strong: [cite key]]"] $ \t -> do
        codes <- codesIn (styleOf (markup t) (body ["folio = { position = \"frame\", format = \"{n}\" }" | "[folio" `T.isInfixOf` t])) [("a.gm", "本文。\n")]
        assertEqual (T.unpack t) ["G02356"] codes
      forM_ [("[folio: 字]", "G02038"), ("[nope]", "G02022"), ("[style nothing: 字]", "G02018"), ("[strong: 字", "G01017")] $ \(t, code) -> do
        codes <- codesIn (styleOf (markup t) (body ["folio = { position = \"frame\", format = \"{n}\" }" | "[folio" `T.isInfixOf` t])) [("a.gm", "本文。\n")]
        assertEqual (T.unpack t) [code] (take 1 codes)
      both <- codesIn (styleOf (markup "字" <> "\ntext = \"字\"") (body [])) [("a.gm", "本文。\n")]
      both @?= ["G03436"]
  ]

-- | A manifest for PDF of chapters written as they are.
chaptersOf :: [Text] -> BS.ByteString
chaptersOf entries = TE.encodeUtf8 ("chapters = [" <> T.intercalate ", " entries <> "]\n" <> T.dropWhile (/= '\n') (manifestToml testManifest {tmTargets = ["pdf"]}))
