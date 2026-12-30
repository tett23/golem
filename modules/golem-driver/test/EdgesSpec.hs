{- | The dyed and gilded edges of [production.edges] (root ADR 0845), as a
build writes them and tells the pages whose colours show on them. What golem
cover says of them is tested in golem-cli, and what manifest.toml refuses in
golem-project.
-}
module EdgesSpec (edgesTests) where

import Control.Monad (forM_)
import Data.Aeson (Value (..), encode)
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Foldable (toList)
import Data.List (permutations, sort, subsequences)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Syntax
import ProductionSpec hiding (productionTests)
import Support
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | [production] with the paper of the body.
production :: T.Text
production = "\n[production]\nmethod = \"perfect\"\nbody-paper = { name = \"上質紙\", grammage-gsm = 81.4, thickness-mm = 0.1 }\n"

-- | [production.edges] of a finish, sides and a colour.
edges :: T.Text -> [T.Text] -> T.Text -> T.Text
edges finish sides color = "\n[production.edges]\nfinish = \"" <> finish <> "\"\nsides = " <> T.show sides <> "\ncolor = '" <> color <> "'\n"

gilt :: [T.Text] -> T.Text
gilt sides = edges "foil" sides "金"

-- | A page of 128 mm by 182 mm bound on the left, with a bleed of 3 mm, and a gradient.
bleeding :: BS.ByteString
bleeding =
  replaceIn "size = \"A5\"" "size = \"B6\"\nbleed = \"3mm\"" horizontalStyle
    <> "\n[color.swatches]\nk = { cmyk = [0, 0, 0, 100] }\nc = { cmyk = [100, 0, 0, 0] }\n\n[gradients.g]\nkind = \"linear\"\nfrom = [\"0mm\", \"0mm\"]\nto = [\"100mm\", \"0mm\"]\nstops = [{ at = 0, color = \"k\" }, { at = 1, color = \"c\" }]\n"

-- | A page with a filled shape, by its path in mm from the top left of the trimmed page.
filled :: T.Text -> T.Text
filled path = "本文\n\n@path d=\"" <> path <> "\" fill=\"gradient:g\"\n"

pagesWith :: [T.Text] -> T.Text
pagesWith = T.intercalate "\n\n@page-break\n\n"

{- | What a build reports of the edges: where in manifest.toml, and the pages.
Any error is reported too.
-}
told :: BS.ByteString -> T.Text -> T.Text -> [(FilePath, BS.ByteString)] -> IO [(T.Text, [Integer])]
told style table source files = withSystemTempDirectory "golem-edges" $ \tmp -> do
  let manifest = manifestWith (production <> table)
  writeProject tmp manifest style source files
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
  [diagMessage d | d <- brDiagnostics r, isError d] @?= []
  p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
  let edgesOf ds = [d | d <- ds, diagCode d == DiagnosticCode "G08168"]
      found = edgesOf (brDiagnostics r)
  map diagSeverity found @?= map (const Notice) found
  -- golem preflight reports the same
  map diagMessage (edgesOf (prDiagnostics p)) @?= map diagMessage found
  pure
    [ (T.takeWhile (`notElem` (",]" :: String)) (TE.decodeUtf8 (BS.drop (spanStart (diagSpan d)) manifest)), concat [ps | ("pdf-pages", FactInts ps) <- diagFacts d])
    | d <- found
    ]

edgesTests :: TestTree
edgesTests =
  testGroup
    "[production.edges] (root ADR 0845)"
    [ testCase "root ADR 0845 I1, I2: edges are listed fore, head, tail, one for each side written, and the PDF is as without them" $ do
        plain <- make id (manifestWith production) b6Style (pages 2)
        (_, pdf) <- pdfOf "pdf" plain
        edgesOf plain >>= (@?= [])
        forM_ [order | sides <- subsequences ["fore", "head", "tail"], not (null sides), order <- permutations sides] $ \sides -> do
          made <- make id (manifestWith (production <> gilt sides)) b6Style (pages 2)
          mErrors made @?= []
          (_, pdf') <- pdfOf "pdf" made
          assertBool (show sides) (pdf == pdf')
          found <- edgesOf made
          map (KeyMap.lookup "side") found @?= map (Just . String) (sort sides),
      testCase "root ADR 0845 I2, I3: every key of an edge, in the order of the table, and the colour as it is written" $
        forM_ [("dye", " No.3 ＃＆\"赤\"\\ "), ("foil", "ホログラム箔 <A>")] $ \(finish, color) -> do
          made <- make id (manifestWith (production <> edges finish ["head"] color)) b6Style (pages 2)
          bytes <- fileOf "pdf/production.json" made
          let expected = [("side", String "head"), ("finish", String finish), ("color", String color), ("pdf", Null), ("pdfSha256", Null), ("widthMm", Null), ("heightMm", Null), ("bleedMm", Null), ("template", Bool False)]
          edgesOf made >>= (@?= [KeyMap.fromList expected])
          let written = "\"edges\":[{" <> BS.intercalate "," [BL.toStrict (encode (Key.toText key) <> ":" <> encode value) | (key, value) <- expected] <> "}]"
          assertBool (show bytes) (written `BS.isInfixOf` bytes),
      testCase "root ADR 0845 A1: a book with a gilt head, and one with dyed edges" $ do
        plain <- textOf =<< make id (manifestWith production) b6Style (pages 2)
        gilded <- textOf =<< make id (manifestWith (production <> gilt ["head"])) b6Style (pages 2)
        dyed <- textOf =<< make id (manifestWith (production <> edges "dye" ["tail", "fore"] "赤 No.3")) b6Style (pages 2)
        take (length plain) gilded @?= plain
        drop (length plain) gilded
          @?= [ "小口の加工: 箔、天、金",
                "断面を整えるために、仕上がりが 1〜2 mm 小さくなる例がある。仕上がりの寸法を印刷所に確かめる。",
                "表紙の PP と一緒に注文できるかは、加工と印刷所によって違う。印刷所の条件と照らす。"
              ]
        drop (length plain) dyed
          @?= [ "小口の加工: 染め、小口と地、赤 No.3",
                "表紙の PP と一緒に注文できるかは、加工と印刷所によって違う。印刷所の条件と照らす。"
              ],
      testCase "root ADR 0845 I4: the pages told are those with a fill over the line of the side" $ do
        let source =
              pagesWith $
                map
                  filled
                  [ "M 10 -3 L 60 -3 L 60 20 L 10 20 Z", -- 1, over the head
                    "M -3 50 L 20 50 L 20 80 L -3 80 Z", -- 2, over the left: the fore edge of an even page
                    "M -3 50 L 20 50 L 20 80 L -3 80 Z", -- 3, over the left: the gutter of an odd one
                    "M 10 150 L 60 150 L 60 185 L 10 185 Z", -- 4, over the tail
                    "M 100 50 L 131 50 L 131 80 L 100 80 Z", -- 5, over the right: the fore edge
                    "M 0 0 L 128 0 L 128 182 L 0 182 Z", -- 6, up to every line
                    "M 129 -3 L 131 -3 L 131 185 L 129 185 Z", -- 7, all of it out of the page
                    "M 10 20 C 10 -6 60 -6 60 20 Z", -- 8, the control points alone over the head
                    "M -3 -3 L 131 -3 L 131 185 L -3 185 Z" -- 9, the whole page
                  ]
                  <> ["本文"]
            pagesOf' = [("\"fore\"", [2, 5, 9]), ("\"head\"", [1, 9]), ("\"tail\"", [4, 9])]
        forM_ [pagesOf', take 1 pagesOf'] $ \sides ->
          told bleeding (gilt [T.filter (/= '"') side | (side, _) <- sides]) source [] >>= (@?= sides)
        -- at the value of the side, in the order written
        told bleeding (gilt ["tail", "head"]) source [] >>= (@?= [("\"tail\"", [4, 9]), ("\"head\"", [1, 9])])
        told bleeding "" source [] >>= (@?= [])
        message <- withSystemTempDirectory "golem-edges" $ \tmp -> do
          writeProject tmp (manifestWith (production <> gilt ["fore"])) bleeding (pagesWith [filled "M -3 -3 L 131 -3 L 131 185 L -3 185 Z" | _ <- [1 .. 14 :: Int]]) []
          r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
          pure [diagMessage d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G08168"]
        message @?= ["小口の仕上がりの線を越える図版か塗りがあり、加工する断面にその色が出ます（PDF の 1〜14 ページ目）"],
      testCase "root ADR 0845 A2, I4: a figure over the fore edge is told by its page, one up to the lines is not" $ do
        img <- tinyImage
        let figure extent = figureWith (" extent=" <> extent)
        told bleeding (edges "dye" ["fore"] "赤") (longPara 2 <> figure "bleed" <> longPara 2) img >>= (@?= [("\"fore\"", [2])])
        told bleeding (edges "dye" ["fore"] "赤") (longPara 2 <> figure "trim" <> longPara 2) img >>= (@?= [])
        told bleeding (edges "dye" ["fore"] "赤") (longPara 2 <> figureWith "" <> longPara 2) img >>= (@?= []),
      testCase "root ADR 0845 I4: the image of a frame is told as far as its frame shows it" $ do
        img <- tinyImage
        let framed :: Int -> BS.ByteString
            framed y = bleeding <> TE.encodeUtf8 ("\n[frames.photo]\npath = \"M 113 " <> T.show y <> " L 118 " <> T.show y <> " L 118 " <> T.show (y + 80) <> " L 113 " <> T.show (y + 80) <> " Z\"\nfit = \"fill-proportionally\"\n")
            source = "@frame photo\n  @figure images/tiny.jpg alt=写真\n\n本文。\n"
        -- the image is wider than the frame, and what the frame hides goes on over the fore edge
        told (framed (-3)) (gilt ["fore", "head", "tail"]) source img >>= (@?= [("\"head\"", [1])])
        told (framed 50) (gilt ["fore", "head", "tail"]) source img >>= (@?= []),
      testCase "root ADR 0845 I4: the background of a paragraph over the head, and either side of a page without a gutter" $ do
        -- the background of the first line is half the space between lines above it
        let boxed top = replaceIn "top = \"18mm\"" ("top = \"" <> top <> "\"") bleeding <> "\n[paragraph-styles.pale]\nbackground = \"c\"\n"
        told (boxed "0mm") (gilt ["fore", "head", "tail"]) "@style pale\n本文\n" [] >>= (@?= [("\"head\"", [1])])
        told (boxed "18mm") (gilt ["fore", "head", "tail"]) "@style pale\n本文\n" [] >>= (@?= [])
        let single = replaceIn "gutter = " "left = " (replaceIn "binding = \"left\"" "layout = \"single\"" bleeding)
        told single (gilt ["fore"]) (pagesWith (map filled ["M -3 50 L 20 50 L 20 80 L -3 80 Z", "M 100 50 L 131 50 L 131 80 L 100 80 Z", "M 10 50 L 20 50 L 20 80 L 10 80 Z"])) [] >>= (@?= [("\"fore\"", [1, 2])])
    ]
  where
    figureWith args = "@nonumber\n@figure images/tiny.jpg alt=\"t\"" <> args <> "\n  キャプション。\n\n"
    edgesOf made = do
      fields <- fieldsOf =<< fileOf "pdf/production.json" made
      case KeyMap.lookup "edges" fields of
        Just (Array found) -> pure [edge | Object edge <- toList found]
        other -> assertFailure (show other)
    textOf made = T.lines . TE.decodeUtf8 <$> fileOf "pdf/production.txt" made
