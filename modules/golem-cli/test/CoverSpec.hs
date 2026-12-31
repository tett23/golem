module CoverSpec (coverTests) where

import Control.Monad (forM_)
import Data.Aeson (Value (..), eitherDecodeStrict', encode, object, toJSON, (.=))
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Foldable (toList)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.List (isInfixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Scientific (toRealFloat)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Cli.Cover.Config
import Golem.Length qualified as Length
import Golem.Pdf qualified as Pdf
import Golem.Pdf.Rect (Rect (..))
import Golem.TestSupport.ExternalTool (needsTool)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Numeric (showHex)
import System.Directory (createDirectory, createDirectoryIfMissing, doesDirectoryExist, findExecutable, listDirectory, removeFile)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode, readProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase, (@?=))

coverTests :: TestTree
coverTests =
  testGroup
    "golem cover (root ADR 0697)"
    [ testGroup
        "root ADR 0697 I1: calculate the spine from physical leaves"
        [ testCase "97 and 98 pages use 49 leaves, with a signed correction" $ do
            width (automatic "97" "") >>= (@?= 49 % 10)
            width (automatic "98" ", \"adjustmentMm\": 0.125") >>= (@?= 201 % 40)
            width (automatic "97" ", \"adjustmentMm\": -0.1") >>= (@?= 24 % 5),
          testCase "an explicit decimal does not require paper thickness" $
            checked (config "cover" "left" "" "{\"widthMm\": 4.125}" []) >>= (@?= 33 % 8) . planSpineMm,
          testCase "automatic spine requires thickness and positive physical pages and width" $ do
            rejects "thicknessMm" (config "cover" "left" "" (automatic "97" "") [])
            rejects "bodyPages" (config "cover" "left" thickness (automatic "0" "") [])
            rejects "bodyPages" (config "cover" "left" thickness (automatic "1.5" "") [])
            rejects "spine" (config "cover" "left" thickness (automatic "2" ", \"adjustmentMm\": -1") [])
        ],
      testGroup
        "root ADR 0697 I2, I3: resolve panels and validate trim boxes"
        [ testCase "binding reverses the panel order while keeping each panel's width" $ do
            right <- checked (config "jacket" "right" thickness explicit jacket)
            left <- checked (config "jacket" "left" thickness explicit jacket)
            planPanels right
              @?= zip ["front-flap", "front", "spine", "back", "back-flap"] (panels [7, 27, 127, 132, 232] [20, 100, 5, 100, 30])
            planPanels left
              @?= zip ["back-flap", "back", "spine", "front", "front-flap"] (panels [7, 37, 137, 142, 242] [30, 100, 5, 100, 20])
            planMedia right @?= MmRect 0 0 270 165
            planTrim right @?= MmRect 7 9 255 150
            planBleed right @?= MmRect 4 6 261 156,
          testCase "default media and trim include bleed on all sides" $ do
            p <- checked (config "cover" "right" thickness explicit [])
            planMedia p @?= MmRect 0 0 211 156
            planTrim p @?= MmRect 3 3 205 150
            planBleed p @?= planMedia p
            planPanels p
              @?= zip ["front", "spine", "back"] [MmRect 3 3 100 150, MmRect 103 3 5 150, MmRect 108 3 100 150],
          testCase "trim must match the panel total and bleed must fit even by one millimetre" $ do
            rejects "trim" (config "cover" "left" thickness explicit ["\"trim\": {\"leftMm\": 3, \"topMm\": 3, \"widthMm\": 204, \"heightMm\": 150}"])
            rejects "media" (config "cover" "left" thickness explicit ["\"media\": {\"widthMm\": 210, \"heightMm\": 156}"])
            rejects "media" (config "cover" "left" thickness explicit ["\"trim\": {\"leftMm\": 2, \"topMm\": 3, \"widthMm\": 205, \"heightMm\": 150}"])
        ],
      testCase "paper grammage and ream units stay distinct in plan JSON" $ do
        p <- checked (config "cover" "left" thickness explicit [])
        case planJson p of
          Object fields -> do
            KeyMap.lookup "bodyPaper" fields @?= Just (object ["name" .= ("body" :: T.Text), "thicknessMm" .= (0.1 :: Double), "weight" .= object ["grammageGsm" .= (80 :: Int)]])
            KeyMap.lookup "outputPaper" fields
              @?= Just (object ["name" .= ("stock" :: T.Text), "weight" .= object ["kg" .= (110 :: Int), "widthMm" .= (788 :: Int), "heightMm" .= (1091 :: Int), "sheets" .= (1000 :: Int)]])
            KeyMap.lookup "finish" fields @?= Just (String "pp-matte")
            KeyMap.lookup "template" fields @?= Just (Bool True)
          _ -> assertFailure "expected a plan object",
      testCase "reject ambiguous and incomplete settings before planning" $ do
        rejects "spine" (config "cover" "left" thickness "{\"widthMm\": 5, \"bodyPages\": 30}" [])
        rejects "backFlapMm" (config "jacket" "left" thickness explicit ["\"frontFlapMm\": 20"])
        rejects "frontFlapMm" (config "cover" "left" thickness explicit ["\"frontFlapMm\": 20"])
        rejects "widthMm" (config "cover" "left" thickness "{\"widthMm\": 1e1000000}" [])
        rejects "artwork" (config "cover" "left" thickness explicit ["\"artwork\": \"../outside.pdf\""]),
      testCase "root ADR 0697 I4, I5: keep lamination out of print marks" $
        withSystemTempDirectory "golem-cover-test" $ \root -> do
          let input = root </> "jacket.json"
              matte = root </> "matte"
              gloss = root </> "gloss"
              src = config "jacket" "right" thickness explicit jacket
              (prefix, suffix) = BS.breakSubstring "pp-matte" src
              glossy = prefix <> "pp-gloss" <> BS.drop (BS.length "pp-matte") suffix
          BS.writeFile input src
          writeBundle input matte
          BS.writeFile input glossy
          writeBundle input gloss
          pdf <- BS.readFile (matte </> "jacket.pdf")
          BS.readFile (gloss </> "jacket.pdf") >>= (@?= pdf)
          checkFinishing "pp-matte" pdf matte
          checkFinishing "pp-gloss" pdf gloss
          let existing = root </> "existing"
          createDirectory existing
          (failed, _, _) <- readProcessWithExitCode "golem" ["cover", input, "--output", existing] ""
          failed @?= ExitFailure 1
          listDirectory existing >>= (@?= []),
      testCase "root ADR 0697 A2: artwork with panel-boundary colours keeps physical dimensions and boxes" $
        withSystemTempDirectory "golem-cover-art-test" $ \root -> do
          let artPath = root </> "artwork.pdf"
              input = root </> "jacket.json"
              out = root </> "out"
          BS.writeFile artPath (panelBoundaryArtworkPdf 270 165)
          BS.writeFile input (config "jacket" "right" thickness explicit (jacket <> ["\"artwork\": \"artwork.pdf\""]))
          writeBundle input out
          pdf <- BS.readFile (out </> "jacket.pdf")
          checkFinishing "pp-matte" pdf out
          decoded <- eitherDecodeStrict' <$> BS.readFile (out </> "finishing.json")
          case decoded of
            Right (Object fields) -> KeyMap.lookup "template" fields @?= Just (Bool False)
            Right _ -> assertFailure "expected a finishing object"
            Left err -> assertFailure err
          case Pdf.importPage 1 pdf of
            Left err -> assertFailure (T.unpack (Pdf.importErrorText err))
            Right imported -> do
              let (wPt, hPt) = Pdf.ipSize imported
              assertBool "media width is 270mm" (abs (wPt - 270 * 72 / 25.4) < 1 % 1000)
              assertBool "media height is 165mm" (abs (hPt - 165 * 72 / 25.4) < 1 % 1000)
          assertBool "MediaBox present" ("/MediaBox [0 0 765.3543 467.7165]" `BS.isInfixOf` pdf),
      testCase "root ADR 0842 I8: a cover whose spine is stated or reckoned keeps the bytes of version 1" $
        withSystemTempDirectory "golem-cover-bytes" $ \root ->
          -- the digests are of the files Golem wrote before spine could be read from production.json (v0.1.0-rc4)
          forM_
            [ (config "cover" "left" "" "{\"widthMm\": 4.125}" [], "159f4e72278d794d1d9cefa41ed9b7e21f4a0c78e19a293e88bd235977df92e0"),
              (config "cover" "right" thickness (automatic "97" ", \"adjustmentMm\": 0.3") [], "28b5130336bf196ecf0110f7ccfc2fc505ba36cf551d91e0fe1f8172748d3fb9"),
              (config "jacket" "right" thickness explicit jacket, "82015b0a44894817e85de8f910efdd88d8f7aafe1b4b0fff73badda9213999a2")
            ]
            $ \(source, digest) -> do
              let input = root </> "cover.json"
                  out = root </> T.unpack digest
              BS.writeFile input source
              writeBundle input out
              BS.readFile (out </> "finishing.json") >>= (@?= digest) . hexOf,
      testCase "root ADR 0842 I6: the spine is the block thickness and the correction, in finishing.json version 2" $
        forM_ [("", 49 % 10, Number 0), (", \"adjustmentMm\": 0.3", 52 % 10, Number 0.3), (", \"adjustmentMm\": -0.1", 48 % 10, Number (-0.1))] $ \(adjustment, expected, recorded) ->
          forM_ [("cover", "left", []), ("jacket", "right", ["\"frontFlapMm\": 20", "\"backFlapMm\": 30"])] $ \(kind, binding, extras) ->
            withOrder (instructions [("binding", String (TE.decodeUtf8 binding))]) (produced kind binding adjustment extras) $ \root run -> do
              (code, err) <- run
              (code, err) @?= (ExitSuccess, "")
              fields <- objectOf =<< BS.readFile (root </> "out/finishing.json")
              KeyMap.lookup "version" fields @?= Just (Number 2)
              KeyMap.lookup "binding" fields @?= Just (String (TE.decodeUtf8 binding))
              KeyMap.lookup "die" fields @?= Just Null
              Set.fromList (KeyMap.keys fields) @?= Set.fromList ["version", "pdfSha256", "page", "kind", "trimBox", "bleedBox", "panels", "paper", "spine", "finish", "template", "binding", "die"]
              KeyMap.lookup "spine" fields
                @?= Just (object ["mode" .= ("production" :: T.Text), "widthMm" .= Number (fromRational expected), "productionPdfSha256" .= hexOf bodyPdf, "blockThicknessMm" .= Number 4.9, "adjustmentMm" .= recorded])
              case KeyMap.lookup "paper" fields of
                Just (Object papers) -> KeyMap.lookup "body" papers @?= Just bodyPaper
                other -> assertFailure (show other),
      testCase "root ADR 0842 I7: a book of single pages has no side of binding to compare" $
        withOrder (instructions [("binding", Null)]) (produced "cover" "right" "" []) $
          \_ run -> run >>= (@?= (ExitSuccess, "")),
      testCase "root ADR 0842 I7: production.json that is not of the cover, of the PDF or of version 1 is refused, and nothing is written"
        $ forM_
          ( [("one key each: " <> show (KeyMap.keys (KeyMap.fromList [(key, value)])), instructions [(key, value)], area) | (key, value, area) <- wrongValues]
              <> [("without " <> show key, KeyMap.delete key (instructions []), Key.toText key) | key <- KeyMap.keys (instructions [])]
          )
        $ \(name, order, area) -> withOrder order (produced "cover" "left" "" []) $ \root run -> do
          (code, err) <- run
          assertEqual name (ExitFailure 1) code
          assertBool (name <> ": " <> err) (T.unpack area `isInfixOf` err)
          listDirectory root >>= (@?= ["body.pdf", "cover.json", "production.json"]) . sort,
      testCase "root ADR 0842 I7: a cover of another size, side or paper, a spine with no width and a body made again are refused" $ do
        let right = instructions []
            refused area order source prepare = withOrder order source $ \root run -> do
              () <- prepare root
              (code, err) <- run
              code @?= ExitFailure 1
              assertBool err (area `isInfixOf` err)
              doesDirectoryExist (root </> "out") >>= (@?= False)
            keep _ = pure ()
            cover = produced "cover" "left" "" []
        refused "trim" right (swap "\"widthMm\": 100," "\"widthMm\": 100.001," cover) keep
        refused "trim" right (swap "\"heightMm\": 150," "\"heightMm\": 149.999," cover) keep
        refused "binding" right (produced "cover" "right" "" []) keep
        refused "bodyPaper" right (swap "\"outputPaper\"" "\"bodyPaper\": {\"name\": \"body\", \"weight\": {\"grammageGsm\": 80}},\"outputPaper\"" cover) keep
        refused "spine" right (produced "cover" "left" ", \"adjustmentMm\": -4.9" []) keep
        refused "SHA-256" right cover (\root -> BS.writeFile (root </> "body.pdf") "made again")
        refused "body.pdf" right cover (\root -> removeFile (root </> "body.pdf"))
        refused "production.json" right cover (\root -> removeFile (root </> "production.json"))
        refused "file" right (swap "\"production.json\"" "\"../production.json\"" cover) keep
        refused "mode" right (swap "\"mode\": \"production\"" "\"mode\": \"automatic\"" cover) keep
        refused "bodyPages" right (swap "\"file\"" "\"bodyPages\": 97, \"file\"" cover) keep,
      testCase "root ADR 0847 I2: the spine has the sheets of production.json, and sheets not of its table are refused" $ do
        let sheet =
              [ ("kind", String "title"),
                ("position", String "after-page"),
                ("afterPage", Number 16),
                ("leaves", Number 1),
                ("paper", bodyPaper),
                ("color", Null),
                ("pdf", String "insert-1.pdf"),
                ("pdfSha256", String (hexOf "sheet"))
              ]
            flyleaf = change [("kind", String "flyleaf"), ("position", String "front"), ("afterPage", Null), ("color", String "黒"), ("pdf", Null), ("pdfSha256", Null)]
            change = foldr (uncurry KeyMap.insert) (KeyMap.fromList sheet)
            order sheets = instructions [("inserts", toJSON (map Object sheets)), ("blockThicknessMm", Number 5.1)]
        withOrder (order [flyleaf, change []]) (produced "cover" "left" "" []) $ \root run -> do
          run >>= (@?= (ExitSuccess, ""))
          fields <- objectOf =<< BS.readFile (root </> "out/finishing.json")
          case KeyMap.lookup "spine" fields of
            Just (Object spine) -> KeyMap.lookup "widthMm" spine @?= Just (Number 5.1)
            other -> assertFailure (show other)
        forM_
          ( [KeyMap.delete key (change []) | (key, _) <- sheet]
              <> map
                change
                [ [("kind", String "bookmark")],
                  [("position", String "middle")],
                  [("afterPage", Null)],
                  [("position", String "front")],
                  [("leaves", Number 0)],
                  [("paper", Null)],
                  [("color", String "")],
                  [("pdf", String "../insert-1.pdf")],
                  [("pdfSha256", Null)],
                  [("pdfSha256", String "00")],
                  [("added", Null)]
                ]
          )
          $ \wrong -> withOrder (order [wrong]) (produced "cover" "left" "" []) $ \root run -> do
            (code, err) <- run
            assertEqual (show wrong) (ExitFailure 1) code
            assertBool err ("inserts" `isInfixOf` err)
            doesDirectoryExist (root </> "out") >>= (@?= False),
      testCase "root ADR 0845 I5, A3: the edges and the finish of the cover are told side by side, and the files are as without them" $ do
        let edge finish color side =
              Object (KeyMap.fromList ([("side", String side), ("finish", String finish), ("color", String color), ("template", Bool False)] <> [(key, Null) | key <- ["pdf", "pdfSha256", "widthMm", "heightMm", "bleedMm"]]))
            source finish = swap "\"finish\": \"pp-matte\"" ("\"finish\": \"" <> finish <> "\"") (produced "cover" "left" "" [])
            made order finish = do
              kept <- newIORef Nothing
              withOrder order (source finish) $ \root run -> do
                (code, err) <- run
                assertEqual err ExitSuccess code
                files <- mapM (BS.readFile . (root </>)) ["out/cover.pdf", "out/finishing.json"]
                (planned, _, planErr) <- readProcessWithExitCode "golem" ["cover", root </> "cover.json", "--plan"] ""
                (planned, planErr) @?= (ExitSuccess, err)
                writeIORef kept (Just (files, err))
              readIORef kept >>= maybe (assertFailure "not run") pure
        forM_ ["none", "pp-gloss", "pp-matte"] $ \finish -> do
          (plain, silent) <- made (instructions []) finish
          silent @?= ""
          forM_ [("dye", "染め"), ("foil", "箔")] $ \(edgeFinish, name) -> do
            (files, err) <- made (instructions [("edges", toJSON [edge edgeFinish "赤 No.3" side | side <- ["fore", "tail"]])]) finish
            files @?= plain
            length (lines err) @?= 1
            forM_ [name, "赤 No.3", "小口", "地", BC.unpack finish] $ \word -> assertBool err (word `isInfixOf` err)
            assertBool err (not ("天" `isInfixOf` err))
        let gilt = edge "foil" "金"
            change changed = \case
              Object fields -> Object (foldr (uncurry KeyMap.insert) fields changed)
              other -> other
        forM_
          ( [[gilt "head", gilt "fore"], [gilt "head", gilt "head"], [gilt "head", edge "dye" "金" "tail"], [gilt "head", edge "foil" "銀" "tail"], [gilt "spine"], [edge "gauffer" "金" "head"], [edge "foil" "" "head"]]
              <> [[change [(key, value)] (gilt "head")] | (key, value) <- [("color", Null), ("pdf", String "edge.pdf"), ("widthMm", Number 5), ("template", Bool True), ("added", Null)]]
              <> [[Object (KeyMap.delete key fields)] | Object fields <- [gilt "head"], key <- KeyMap.keys fields]
          )
          $ \wrong -> withOrder (instructions [("edges", toJSON wrong)]) (produced "cover" "left" "" []) $ \root run -> do
            (code, err) <- run
            assertEqual (show wrong) (ExitFailure 1) code
            assertBool err ("edges" `isInfixOf` err)
            doesDirectoryExist (root </> "out") >>= (@?= False),
      testCase "root ADR 0842 A2, root ADR 0847 A3: a book made again with two pages more, or with flyleaves, has a spine thicker by them" $
        withSystemTempDirectory "golem-cover-book" $ \root -> do
          latin <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
          ja <- BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf"
          createDirectoryIfMissing True (root </> "fonts")
          BS.writeFile (root </> "fonts/latin.otf") latin
          BS.writeFile (root </> "fonts/ja.otf") ja
          BS.writeFile (root </> "manifest.toml") . TE.encodeUtf8 $
            manifestToml testManifest {tmTargets = ["pdf"]} <> "\n[production]\nmethod = \"perfect\"\n\n[production.body-paper]\nname = \"上質紙\"\ngrammage-gsm = 81.4\nthickness-mm = 0.1\n"
          BS.writeFile
            (root </> "style.toml")
            "[page]\nsize = \"B6\"\nbinding = \"right\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 20\nline-pitch = \"15pt\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nlatin = \"fonts/latin.otf\"\nja = \"fonts/ja.otf\"\n"
          BS.writeFile (root </> "cover.json")
            $ swap "\"widthMm\": 100," "\"widthMm\": 128," . swap "\"heightMm\": 150," "\"heightMm\": 182," . swap "\"production.json\"" "\"build/pdf/production.json\""
            $ produced "cover" "right" ", \"adjustmentMm\": 0.3" []
          let spineOf (n, out) = do
                TIO.writeFile (root </> "a.gm") (T.intercalate "\n\n@page-break\n\n" (replicate n "本文") <> "\n")
                (built, _, err) <- readCreateProcessWithExitCode (proc "golem" ["build", "--target", "pdf"]) {cwd = Just root} ""
                assertEqual err ExitSuccess built
                writeBundle (root </> "cover.json") (root </> out)
                fields <- objectOf =<< BS.readFile (root </> out </> "finishing.json")
                case KeyMap.lookup "spine" fields of
                  Just (Object spine) -> pure (KeyMap.lookup "widthMm" spine)
                  other -> assertFailure (show other)
          mapM spineOf [(160, "first"), (162, "second")] >>= (@?= [Just (Number 8.3), Just (Number 8.4)])
          -- root ADR 0847 A3: two flyleaves widen the spine by their thickness
          BS.appendFile (root </> "manifest.toml") (BS.concat ["\n[[production.inserts]]\nkind = \"flyleaf\"\nposition = \"" <> place <> "\"\npaper = { name = \"iro\", grammage-gsm = 80, thickness-mm = 0.15 }\n" | place <- ["front", "back"]])
          spineOf (160, "third") >>= (@?= Just (Number 8.6)),
      needsTool "qpdf" (findExecutable "qpdf") $ \locateQpdf ->
        testCase "root ADR 0697 A2: qpdf --check and --json verify cover PDF boxes" $
          withSystemTempDirectory "golem-cover-qpdf-test" $ \root -> do
            qpdf <- locateQpdf
            let artPath = root </> "artwork.pdf"
                input = root </> "jacket.json"
                out = root </> "out"
                pdfPath = out </> "jacket.pdf"
            BS.writeFile artPath (panelBoundaryArtworkPdf 270 165)
            BS.writeFile input (config "jacket" "right" thickness explicit (jacket <> ["\"artwork\": \"artwork.pdf\""]))
            writeBundle input out
            (chkCode, _, chkErr) <- readProcessWithExitCode qpdf ["--check", pdfPath] ""
            assertBool ("qpdf --check failed: " <> chkErr) (chkCode == ExitSuccess)
            (jsonCode, jsonOut, jsonErr) <- readProcessWithExitCode qpdf ["--json", pdfPath] ""
            assertBool ("qpdf --json failed: " <> jsonErr) (jsonCode == ExitSuccess)
            verifyQpdfBoxes (BC.pack jsonOut)
    ]
  where
    width input = planSpineMm <$> checked (config "cover" "left" thickness input [])

-- | A cover whose spine is read from production.json, without the paper of the body.
produced :: ByteString -> ByteString -> ByteString -> [ByteString] -> ByteString
produced kind binding adjustment = swap bodyLine "" . config kind binding "" ("{\"mode\": \"production\", \"file\": \"production.json\"" <> adjustment <> "}")
  where
    bodyLine = "\"bodyPaper\": {\"name\": \"body\", \"weight\": {\"grammageGsm\": 80}},"

swap :: ByteString -> ByteString -> ByteString -> ByteString
swap from to source = case BS.breakSubstring from source of
  (before, rest) | from `BS.isPrefixOf` rest -> before <> to <> BS.drop (BS.length from) rest
  _ -> error ("not in the configuration: " <> show from)

-- | What stands for the PDF of the body: golem cover reads nothing but its digest.
bodyPdf :: ByteString
bodyPdf = "%PDF-1.6 the body"

bodyPaper :: Value
bodyPaper = object ["name" .= ("上質紙" :: T.Text), "weight" .= object ["grammageGsm" .= Number 81.4], "thicknessMm" .= Number 0.1]

-- | production.json of a book of 97 pages, with other values for some keys.
instructions :: [(Key.Key, Value)] -> KeyMap.KeyMap Value
instructions =
  foldr (uncurry KeyMap.insert) known
  where
    known =
      KeyMap.fromList
        [ ("version", Number 1),
          ("pdf", String "body.pdf"),
          ("pdfSha256", String (hexOf bodyPdf)),
          ("pageCount", Number 97),
          ("leaves", Number 49),
          ("trim", object ["widthMm" .= Number 100, "heightMm" .= Number 150]),
          ("trimBox", toJSON [0, 0, 283.4646 :: Double, 425.1969]),
          ("binding", String "left"),
          ("method", String "perfect"),
          ("signature", Null),
          ("thread", Null),
          ("bodyPaper", bodyPaper),
          ("blockThicknessMm", Number 4.9),
          ("die", Null),
          ("edges", toJSON ([] :: [Int])),
          ("inserts", toJSON ([] :: [Int]))
        ]

-- | A value the table of root ADR 0842 or the cover does not have, with the word that names it.
wrongValues :: [(Key.Key, Value, T.Text)]
wrongValues =
  [ ("version", Number 2, "version"),
    ("version", String "1", "version"),
    ("pdf", String "../body.pdf", "pdf"),
    ("pdf", String "other.pdf", "other.pdf"),
    ("pdfSha256", String (T.toUpper (hexOf bodyPdf)), "pdfSha256"),
    ("pdfSha256", String (hexOf "another"), "SHA-256"),
    ("pageCount", Number 0, "pageCount"),
    ("pageCount", Number 1.5, "pageCount"),
    ("leaves", Number 48, "leaves"),
    ("trim", object ["widthMm" .= Number 100], "trim"),
    ("trim", object ["widthMm" .= Number 100, "heightMm" .= Number 151], "trim"),
    ("trimBox", toJSON [0 :: Int, 0, 1], "trimBox"),
    ("binding", String "top", "binding"),
    ("binding", String "right", "binding"),
    ("method", String "saddle", "saddle"),
    ("method", String "glue", "method"),
    ("signature", String "16", "signature"),
    ("thread", Number 1, "thread"),
    ("bodyPaper", object ["name" .= ("上質紙" :: T.Text)], "bodyPaper"),
    ("bodyPaper", Null, "bodyPaper"),
    ("blockThicknessMm", Null, "blockThicknessMm"),
    ("blockThicknessMm", Number (-1), "blockThicknessMm"),
    ("die", String "round", "die"),
    ("edges", Null, "edges"),
    ("inserts", Object KeyMap.empty, "inserts"),
    ("added", Null, "added")
  ]

-- | A folder with production.json, the PDF of the body and the configuration, and golem cover run on it.
withOrder :: KeyMap.KeyMap Value -> ByteString -> (FilePath -> IO (ExitCode, String) -> IO ()) -> IO ()
withOrder order source act = withSystemTempDirectory "golem-cover-order" $ \root -> do
  BS.writeFile (root </> "body.pdf") bodyPdf
  BL.writeFile (root </> "production.json") (encode (Object order))
  BS.writeFile (root </> "cover.json") source
  act root $ do
    (code, _, err) <- readProcessWithExitCode "golem" ["cover", root </> "cover.json", "--output", root </> "out"] ""
    pure (code, err)

objectOf :: ByteString -> IO (KeyMap.KeyMap Value)
objectOf bytes = case eitherDecodeStrict' bytes of
  Right (Object fields) -> pure fields
  other -> assertFailure (show other)

hexOf :: ByteString -> T.Text
hexOf = T.pack . concatMap (\b -> (if b < 16 then "0" else "") <> showHex b "") . BS.unpack . Pdf.sha256

writeBundle :: FilePath -> FilePath -> IO ()
writeBundle input output = do
  (status, _, err) <- readProcessWithExitCode "golem" ["cover", input, "--output", output] ""
  assertBool err (status == ExitSuccess)

checkFinishing :: T.Text -> ByteString -> FilePath -> IO ()
checkFinishing finish pdf root = do
  decoded <- eitherDecodeStrict' <$> BS.readFile (root </> "finishing.json")
  case decoded of
    Right (Object fields) -> do
      KeyMap.lookup "finish" fields @?= Just (String finish)
      KeyMap.lookup "pdfSha256" fields @?= Just (String (T.pack (concatMap hexByte (BS.unpack (Pdf.sha256 pdf)))))
      checkBox fields "trimBox" "/TrimBox [19.8425 17.0079 742.6772 442.2047]" [19.8425, 17.0079, 742.6772, 442.2047]
      checkBox fields "bleedBox" "/BleedBox [11.3386 8.5039 751.1811 450.7087]" [11.3386, 8.5039, 751.1811, 450.7087]
    Right _ -> assertFailure "expected a finishing object"
    Left err -> assertFailure err
  where
    hexByte byte = (if byte < 16 then "0" else "") <> showHex byte ""
    checkBox fields key serialized coords = do
      KeyMap.lookup key fields @?= Just (toJSON (coords :: [Double]))
      assertBool (BC.unpack serialized) (serialized `BS.isInfixOf` pdf)

checked :: ByteString -> IO CoverPlan
checked = either (assertFailure . T.unpack) pure . parseCoverPlan Nothing

rejects :: T.Text -> ByteString -> IO ()
rejects area src = case parseCoverPlan Nothing src of
  Left detail -> assertBool "configuration error names the relevant field" (area `T.isInfixOf` detail)
  Right _ -> assertFailure ("accepted invalid " <> T.unpack area)

config :: ByteString -> ByteString -> ByteString -> ByteString -> [ByteString] -> ByteString
config kind binding bodyThickness spine extras =
  "{" <> BS.intercalate "," (base <> extras) <> "}"
  where
    base =
      [ "\"kind\": \"" <> kind <> "\"",
        "\"binding\": \"" <> binding <> "\"",
        "\"widthMm\": 100",
        "\"heightMm\": 150",
        "\"bodyPaper\": {\"name\": \"body\", \"weight\": {\"grammageGsm\": 80}" <> bodyThickness <> "}",
        "\"outputPaper\": {\"name\": \"stock\", \"weight\": {\"kg\": 110, \"widthMm\": 788, \"heightMm\": 1091, \"sheets\": 1000}}",
        "\"spine\": " <> spine,
        "\"bleedMm\": 3",
        "\"finish\": \"pp-matte\""
      ]

thickness :: ByteString
thickness = ", \"thicknessMm\": 0.1"

automatic :: ByteString -> ByteString -> ByteString
automatic pages rest = "{\"bodyPages\": " <> pages <> rest <> "}"

explicit :: ByteString
explicit = "{\"widthMm\": 5}"

jacket :: [ByteString]
jacket =
  [ "\"frontFlapMm\": 20",
    "\"backFlapMm\": 30",
    "\"trim\": {\"leftMm\": 7, \"topMm\": 9, \"widthMm\": 255, \"heightMm\": 150}",
    "\"media\": {\"widthMm\": 270, \"heightMm\": 165}"
  ]

panels :: [Rational] -> [Rational] -> [MmRect]
panels = zipWith (\x w -> MmRect x 9 w 150)

panelBoundaryArtworkPdf :: Rational -> Rational -> ByteString
panelBoundaryArtworkPdf wMm hMm =
  let mm = Length.toSp Length.Mm
      media = Rect 0 0 (mm wMm) (mm hMm)
      panelBands =
        [ (0, 27, Pdf.Swatch 100 0 0 0),
          (27, 127, Pdf.Swatch 0 100 0 0),
          (127, 132, Pdf.Swatch 0 0 100 0),
          (132, 232, Pdf.Swatch 0 0 0 100),
          (232, wMm, Pdf.Swatch 0 0 0 50)
        ]
      band (x0, x1, color) =
        let l = mm x0
            r = mm x1
            t = mm hMm
            rectPath = Pdf.Path [Pdf.SubPath (l, 0) (map Pdf.LineTo [(r, 0), (r, t), (l, t)]) True]
         in [Pdf.SetColor color, Pdf.FilledPath Pdf.NonZero rectPath]
      marks = concatMap band panelBands
      page = Pdf.Page media media media [Pdf.Artifact Pdf.Layout marks] []
      instanceId = Pdf.instanceId ["panel-boundary-artwork", BC.pack (show page)]
   in Pdf.writePdfWith
        id
        Pdf.Document
          { Pdf.docPages = [page],
            Pdf.docFonts = Map.empty,
            Pdf.docImages = Map.empty,
            Pdf.docForms = Map.empty,
            Pdf.docTitle = "artwork",
            Pdf.docDate = (1970, 1, 1),
            Pdf.docId = Pdf.documentId "urn:golem:cover:test-artwork",
            Pdf.docInstanceId = instanceId,
            Pdf.docProducer = "Golem",
            Pdf.docPdfX = Nothing,
            Pdf.docLang = "ja",
            Pdf.docPdfUa = Nothing,
            Pdf.docStructure = Pdf.structElem Pdf.SDocument [],
            Pdf.docPageLabels = [],
            Pdf.docOutline = [],
            Pdf.docScreen = False
          }

verifyQpdfBoxes :: ByteString -> IO ()
verifyQpdfBoxes raw = case eitherDecodeStrict' raw of
  Left err -> assertFailure ("qpdf --json decode failed: " <> err)
  Right top -> do
    media <- maybe (assertFailure "qpdf --json missing /MediaBox") pure (findBox "/MediaBox" top)
    bleed <- maybe (assertFailure "qpdf --json missing /BleedBox") pure (findBox "/BleedBox" top)
    trim <- maybe (assertFailure "qpdf --json missing /TrimBox") pure (findBox "/TrimBox" top)
    assertBoxClose "MediaBox" [0, 0, 765.3543, 467.7165] media
    assertBoxClose "BleedBox" [11.3386, 8.5039, 751.1811, 450.7087] bleed
    assertBoxClose "TrimBox" [19.8425, 17.0079, 742.6772, 442.2047] trim
    assertContains "MediaBox contains BleedBox" media bleed
    assertContains "BleedBox contains TrimBox" bleed trim
  where
    findBox key (Object m) =
      case KeyMap.lookup key m of
        Just (Array arr) | Just nums <- traverse asDouble (toList arr), length nums == 4 -> Just nums
        _ -> headMaybe [found | v <- KeyMap.elems m, Just found <- [findBox key v]]
    findBox key (Array arr) = headMaybe [found | v <- toList arr, Just found <- [findBox key v]]
    findBox _ _ = Nothing
    headMaybe [] = Nothing
    headMaybe (x : _) = Just x
    asDouble (Number n) = Just (toRealFloat n :: Double)
    asDouble _ = Nothing
    assertBoxClose label expected actual =
      assertBool
        (label <> " mismatch: expected " <> show expected <> ", got " <> show actual)
        (all (< 0.002) (zipWith (\e a -> abs (e - a)) expected actual))
    assertContains label outer inner = case (outer, inner) of
      ([ol, ob, or', ot], [il, ib, ir, it]) ->
        assertBool label (ol <= il && ob <= ib && ir <= or' && it <= ot)
      _ -> assertFailure label
