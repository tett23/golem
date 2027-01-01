{- | The die of a book and of a sheet of panels (root ADR 0843), as a build
writes it. What is refused key by key is tested in golem-project, and the
die of golem cover in golem-cli.
-}
module DieSpec (dieTests) where

import Control.Monad (forM_)
import Data.Aeson (Value (..), eitherDecodeStrict')
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Foldable (toList)
import Data.List (isInfixOf, isPrefixOf, isSuffixOf, tails)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, mapMaybe)
import Data.Scientific (Scientific)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Project.Manifest (pdfOutputName)
import Golem.Syntax (isError)
import ProductionSpec (Written (..), fieldsOf, fileOf, hex, make, manifestWith, pages, pdfOf)
import Support
import System.Directory (listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit
import Text.Read (readMaybe)

production :: T.Text
production = "\n[production]\nmethod = \"perfect\"\n"

-- | A5 bound on a side, with a die.
book :: BS.ByteString -> T.Text -> BS.ByteString
book side die = replaceIn "binding = \"left\"" ("binding = \"" <> TE.decodeUtf8 side <> "\"\nbleed = \"3mm\"") horizontalStyle <> TE.encodeUtf8 (paths "x-from = \"inside\"\n" <> die)

-- | A sheet of two panels of 60 mm by 90 mm with a die and as many plates of cutting lines as named.
sheet :: [T.Text] -> T.Text -> BS.ByteString
sheet plates die =
  "[page]\nsize = { panels = [\"60mm\", \"60mm\"], height = \"90mm\" }\nlayout = \"single\"\nbleed = \"3mm\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 8\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"10mm\", left = \"10mm\" }\n"
    <> TE.encodeUtf8 (paths "" <> T.concat ["\n[[plate]]\nname = \"" <> name <> "\"\nrole = \"cut\"\ncmyk = [0, 65535, 0, 0]\n" | name <- plates] <> die)

-- | An arch of A5, one of the sheet, and a window that is in both.
paths :: T.Text -> T.Text
paths from =
  T.concat
    [ "\n[paths.arch]\npath = \"M 0 75 C 0 -25 148 -25 148 75 L 148 210 L 0 210 Z\"\n" <> from,
      "\n[paths.small]\npath = \"M 0 0 L 120 0 L 120 80 C 120 85 115 90 110 90 L 0 90 Z\"\n" <> from,
      "\n[paths.moon]\npath = \"M 70 60 C 76 60 80 64 80 70 C 80 76 76 80 70 80 Z\"\n" <> from
    ]

table :: T.Text -> T.Text
table keys = "\n[page.die]\n" <> keys

built :: T.Text -> BS.ByteString -> IO Written
built more style = make id (manifestWith more) style (pages 2)

data Command = Command Char [Scientific]
  deriving stock (Eq, Show)

-- | The path operators of a content stream, in their order.
commands :: BS.ByteString -> [Command]
commands = go [] . BC.words
  where
    go _ [] = []
    go ns (w : ws) = case (w, readMaybe (padded (BC.unpack w))) of
      ("m", _) -> Command 'M' (reverse ns) : go [] ws
      ("l", _) -> Command 'L' (reverse ns) : go [] ws
      ("c", _) -> Command 'C' (reverse ns) : go [] ws
      ("h", _) -> Command 'Z' [] : go [] ws
      (_, Just n) -> go (n : ns) ws
      _ -> go [] ws
    -- as Haskell reads a number
    padded = \case
      '-' : ns -> '-' : padded ns
      '.' : ns -> "0." <> ns
      ns -> ns

-- | The path operators of all the streams of a PDF.
drawn :: BS.ByteString -> IO [Command]
drawn pdf = concatMap commands <$> inflateAll pdf

-- | The object die of production.json, and the paths of its outline and its windows.
dieOf :: FilePath -> Written -> IO (KeyMap.KeyMap Value, [[Command]])
dieOf folder made = do
  fields <- fieldsOf =<< fileOf (folder <> "/production.json") made
  case KeyMap.lookup "die" fields of
    Just (Object die) -> pure (die, mapMaybe path (maybe [] pure (KeyMap.lookup "outline" die) <> maybe [] list (KeyMap.lookup "windows" die)))
    other -> assertFailure (show other)
  where
    list = \case
      Array xs -> toList xs
      _ -> []
    path = \case
      Array cs -> traverse command (toList cs)
      _ -> Nothing
    command c = case list c of
      String name : ns | [letter] <- T.unpack name -> Command letter <$> traverse number ns
      _ -> Nothing
    number = \case
      Number n -> Just n
      _ -> Nothing

infixOf :: [Command] -> [Command] -> Bool
infixOf part whole = any (part `isPrefixOf`) (tails whole)

boxes :: BS.ByteString -> [BS.ByteString]
boxes pdf = [BC.takeWhile (/= ']') rest | name <- ["/MediaBox [", "/TrimBox [", "/BleedBox ["], rest <- found name pdf]
  where
    found name bytes = case BS.breakSubstring name bytes of
      (_, rest) | BS.null rest -> []
      (_, rest) -> rest : found name (BS.drop (BS.length name) rest)

dieTests :: TestTree
dieTests =
  testGroup
    "[page.die] (root ADR 0843)"
    [ testCase "root ADR 0843 I2, I3: a die leaves the PDF of a book as it is, wherever its table is written" $
        forM_ ["", "\n[[plate]]\nname = \"Foil\"\nrole = \"foil\"\ncmyk = [0, 20000, 50000, 10000]\n"] $ \plate -> do
          let style = (<> TE.encodeUtf8 plate) . book "left"
          plain <- built production (style "")
          mErrors plain @?= []
          (_, pdf) <- pdfOf "pdf" plain
          forM_
            [ style (table "corner-radius = \"5mm\"\n"),
              style (table "# the arch\noutline = \"arch\"\n# and\nwindows = [\"moon\"]\n"),
              replaceIn "bleed = \"3mm\"\n" "bleed = \"3mm\"\ndie = { windows = [\"moon\"] }\n" (style ""),
              replaceIn "bleed = \"3mm\"\n" "bleed = \"3mm\"\ndie.corner-radius = \"4mm\"\ndie.corners = \"all\"\n" (style ""),
              replaceIn "\n[page.grid]\n" (table "windows = [\"moon\"]\n" <> "\n[page.grid]\n") (style "")
            ]
            $ \cut -> do
              made <- built production cut
              mErrors made @?= []
              fileOf (theBook plain) made >>= assertBool (BC.unpack cut) . (== pdf),
      testCase "root ADR 0843 I4: rounded corners alone have no line, and are in the instructions" $ do
        made <- built production (book "left" (table "corner-radius = \"5mm\"\n"))
        mErrors made @?= []
        Map.member "pdf/die.pdf" (mFiles made) @?= False
        json <- fileOf "pdf/production.json" made
        assertBool (BC.unpack json) ("\"die\":{\"outline\":null,\"corners\":{\"radiusMm\":5,\"at\":[\"topRight\",\"bottomRight\"]},\"windows\":[],\"plate\":null,\"pdf\":null,\"pdfSha256\":null}" `BS.isInfixOf` json)
        text <- TE.decodeUtf8 <$> fileOf "pdf/production.txt" made
        [l | l <- T.lines text, "型: " `T.isPrefixOf` l] @?= ["型: 角丸の半径 5 mm（右上、右下）"],
      testCase "root ADR 0843 I9: fore-edge is the two corners across from the gutter of the first page" $
        forM_ [("left", ["topRight", "bottomRight"]), ("right", ["topLeft", "bottomLeft"])] $ \(side, at) -> do
          (die, _) <- dieOf "pdf" =<< built production (book side (table "corner-radius = \"5mm\"\n"))
          case KeyMap.lookup "corners" die of
            Just (Object corners) -> (toList <$> (KeyMap.lookup "at" corners >>= \case Array xs -> Just xs; _ -> Nothing)) @?= Just (map String at)
            other -> assertFailure (show other),
      testCase "root ADR 0843 I4, I5, A1: die.pdf has the lines of the die where production.json has them, on the sheet of the first page" $
        forM_ [("left", NoMarks), ("right", JapaneseMarks)] $ \(side, marks) -> do
          made <- make (\o -> o {optMarks = marks}) (manifestWith production) (book side (table "outline = \"arch\"\nwindows = [\"moon\"]\n")) (pages 2)
          mErrors made @?= []
          line <- fileOf "pdf/die.pdf" made
          (die, shapes) <- dieOf "pdf" made
          (KeyMap.lookup "pdf" die, KeyMap.lookup "pdfSha256" die, KeyMap.lookup "plate" die, KeyMap.lookup "corners" die) @?= (Just (String "die.pdf"), Just (String (hex line)), Just Null, Just Null)
          length shapes @?= 2
          painted <- drawn line
          assertBool (show (shapes, painted)) (concat shapes `infixOf` painted)
          streams <- inflateAll line
          let content = BS.concat [s | s <- streams, commands s /= []]
          forM_ ["0 0 0 1 K", "0.2835 w"] $ \operator -> assertBool (BC.unpack content) (operator `BS.isInfixOf` content)
          (_, pdf) <- pdfOf' "pdf" made
          boxes line @?= [b | (n, b) <- zip [0 :: Int ..] (boxes pdf), even n]
          assertBool "the same output intent" ("/OutputIntents" `BS.isInfixOf` line == ("/OutputIntents" `BS.isInfixOf` pdf))
          text <- TE.decodeUtf8 <$> fileOf "pdf/production.txt" made
          [l | l <- T.lines text, "型: " `T.isPrefixOf` l] @?= ["型: 変形の輪郭、窓 1 か所、線は die.pdf にある"],
      testCase "root ADR 0843 I5: a window of a book bound on the right is mirrored with its page" $ do
        let startX side = do
              (_, shapes) <- dieOf "pdf" =<< built production (book side (table "windows = [\"moon\"]\n"))
              case shapes of
                [Command 'M' [x, _] : _] -> pure x
                other -> assertFailure (show other)
        left <- startX "left"
        right <- startX "right"
        -- 148 mm of A5, and 3 mm of the bleed on each side
        assertBool (show (left, right)) (abs (left + right - 419.5276 - 17.0079) < 0.0003),
      testCase "root ADR 0843 I4, I5: a sheet with one plate of cutting lines has them on it, at the end of its first page" $ do
        made <- built production (sheet ["Cut"] (table "outline = \"small\"\nwindows = [\"moon\"]\n"))
        mErrors made @?= []
        Map.member "pdf/die.pdf" (mFiles made) @?= False
        (die, shapes) <- dieOf "pdf" made
        (KeyMap.lookup "pdf" die, KeyMap.lookup "pdfSha256" die, KeyMap.lookup "plate" die) @?= (Just Null, Just Null, Just (String "Cut"))
        length shapes @?= 2
        (_, pdf) <- pdfOf "pdf" made
        streams <- filter ((concat shapes `infixOf`) . commands) <$> inflateAll pdf
        length streams @?= 1
        -- nothing is painted after the lines
        forM_ streams $ \s -> assertBool (show (commands s)) (concat shapes `isSuffixOf` commands s)
        plates <- fileOf "pdf/plates.json" made
        assertBool (BC.unpack plates) ("\"version\":2" `BS.isInfixOf` plates && "\"role\":\"cut\"" `BS.isInfixOf` plates)
        text <- TE.decodeUtf8 <$> fileOf "pdf/production.txt" made
        [l | l <- T.lines text, "型: " `T.isPrefixOf` l] @?= ["型: 変形の輪郭、窓 1 か所、線は版 Cut にある"],
      testCase "root ADR 0843 I2: the lines on a plate leave the boxes and the pages of a sheet" $ do
        plain <- built production (sheet ["Cut"] "")
        cut <- built production (sheet ["Cut"] (table "windows = [\"moon\"]\n"))
        (_, whole) <- pdfOf "pdf" plain
        (_, lined) <- pdfOf "pdf" cut
        boxes lined @?= boxes whole,
      testCase "root ADR 0843 I4: with separate the lines are in the PDF of their plate alone" $ do
        let manifest = replaceIn "[targets.pdf]\n" "[targets.pdf]\nfinishing-plates = \"separate\"\n" (manifestWith production)
        made <- make id manifest (sheet ["Cut"] (table "windows = [\"moon\"]\n")) (pages 2)
        mErrors made @?= []
        Map.member "pdf/die.pdf" (mFiles made) @?= False
        (die, shapes) <- dieOf "pdf" made
        KeyMap.lookup "plate" die @?= Just (String "Cut")
        listed <- fileOf "pdf/finishing-plates.json" made
        assertBool (BC.unpack listed) ("\"role\":\"cut\"" `BS.isInfixOf` listed && "\"pages\":[1]" `BS.isInfixOf` listed)
        found <- traverse (fmap (concat shapes `infixOf`) . drawn) (Map.filterWithKey (\k _ -> ".pdf" `isSuffixOf` k) (mFiles made))
        [k | (k, True) <- Map.toList found] @?= [k | k <- Map.keys found, "cut" `isInfixOf` k]
        length (filter id (Map.elems found)) @?= 1,
      testCase "root ADR 0843 I7, I10: a die is told to the printer or stops the build, with each plate, shape and [production]" $
        forM_ [(more, plates, shape) | more <- ["", production], plates <- [[], ["Cut"], ["Cut", "Perf"]], shape <- shapesOfSheet] $ \(more, plates, (shape, line, corner)) -> do
          made <- built more (sheet plates (table shape))
          let expected
                | line && length plates == 2 = ["G03357"]
                | T.null more && (corner || length plates /= 1) = ["G03352"]
                | otherwise = []
              name = show (more, plates, shape)
          assertEqual name (take 1 expected) (take 1 (mErrors made))
          if null expected
            then do
              if T.null more then pure () else dieOf "pdf" made >>= \(die, _) -> assertBool name (all (`KeyMap.member` die) ["outline", "corners", "windows"] && corner == (KeyMap.lookup "corners" die /= Just Null))
              (_, pdf) <- pdfOf' "pdf" made
              onPlate <- drawn pdf
              Map.member "pdf/die.pdf" (mFiles made) @?= (line && null plates)
              assertEqual name (line && length plates == 1) (any isCurve onPlate)
            else Map.keys (mFiles made) @?= [],
      testCase "root ADR 0843 I7: a book without [production] and a fault of a shape leave no file"
        $ forM_
          [ ("", table "corner-radius = \"5mm\"\n", "G03352"),
            ("", table "windows = [\"moon\"]\n", "G03352"),
            (production, "\n[paths.eight]\npath = \"M 0 0 L 148 210 L 148 0 L 0 210 Z\"\nx-from = \"inside\"\n" <> table "outline = \"eight\"\n", "G03353"),
            (production, table "outline = \"small\"\n", "G03354"),
            (production, "\n[paths.near]\npath = \"M 80 70 L 90 60 L 90 80 Z\"\nx-from = \"inside\"\n" <> table "windows = [\"moon\", \"near\"]\n", "G03355"),
            (production, table "corner-radius = \"106mm\"\n", "G03356")
          ]
        $ \(more, die, code) -> do
          made <- built more (book "left" die)
          mErrors made @?= [code]
          Map.keys (mFiles made) @?= [],
      testCase "root ADR 0843: each PDF for print has its die, and the PDF for the screen has none" $ do
        let targets = "\n[targets.pdf-screen]\n\n[pdf-outputs.press]\nfrom = \"pdf\"\n\n[pdf-outputs.reader]\nfrom = \"pdf-screen\"\n"
            named = [TargetNamedPdf n | Just n <- map pdfOutputName ["press", "reader"]]
            all' style = make (\o -> o {optTargets = Just ([TargetPdf, TargetPdfScreen] <> named)}) (manifestWith (production <> targets)) style (pages 2)
        made <- all' (book "left" (table "windows = [\"moon\"]\n"))
        mErrors made @?= []
        [k | k <- Map.keys (mFiles made), "die.pdf" `isSuffixOf` k] @?= ["pdf-outputs/press/die.pdf", "pdf/die.pdf"]
        forM_ ["pdf", "pdf-outputs/press"] $ \folder -> do
          (die, _) <- dieOf folder made
          line <- fileOf (folder <> "/die.pdf") made
          KeyMap.lookup "pdfSha256" die @?= Just (String (hex line))
        cut <- all' (sheet ["Cut"] (table "windows = [\"moon\"]\n"))
        mErrors cut @?= []
        (_, screen) <- pdfOf "pdf-screen" cut
        painted <- drawn screen
        filter isCurve painted @?= [],
      testCase "root ADR 0843: production.json with a die is JSON of six keys" $ do
        json <- fileOf "pdf/production.json" =<< built production (book "left" (table "windows = [\"moon\"]\n"))
        assertBool "decoded" (isJust (either (const Nothing) Just (eitherDecodeStrict' json :: Either String Value)))
        assertBool (BC.unpack json) ("\"die\":{\"outline\":null,\"corners\":null,\"windows\":[[[\"M\"," `BS.isInfixOf` json),
      testCase "root ADR 0843: the kept copy of the book is that of its body, not of the die" $
        withSystemTempDirectory "golem-die" $ \tmp -> do
          writeProject tmp (manifestWith production) (book "left" (table "windows = [\"moon\"]\n")) (pages 2) []
          r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider, optKeptPdfs = KeepPdfs}
          [d | d <- brDiagnostics r, isError d] @?= []
          kept <- listDirectory (tmp </> ".golem/kept-pdf/pdf")
          records <- mapM (\folder -> fieldsOf =<< BS.readFile (tmp </> ".golem/kept-pdf/pdf" </> folder </> "kept.json")) kept
          [name | record <- records, Just (Object pdf) <- [KeyMap.lookup "pdf" record], Just name <- [KeyMap.lookup "file" pdf]]
            @?= ["urn-uuid-11111111-2222-4333-8444-555555555555.pdf"],
      testCase "root ADR 0843: a book whose PDF has the name of die.pdf is refused, and nothing is written" $ do
        let named name shape = do
              made <- make id (replaceIn "urn:uuid:11111111-2222-4333-8444-555555555555" name (manifestWith production)) (book "left" (table shape)) (pages 2)
              assertEqual (show (name, Map.keys (mFiles made))) (null (mErrors made)) (not (Map.null (mFiles made)))
              pure (mErrors made)
        -- a file system may take Die.pdf and die.pdf for one file
        mapM (`named` "windows = [\"moon\"]\n") ["die", "Die", "die-1"] >>= (@?= [["G08169"], ["G08169"], []])
        -- the round corners alone have no die.pdf
        named "die" "corner-radius = \"5mm\"\n" >>= (@?= [])
    ]
  where
    isCurve = \case
      Command 'C' _ -> True
      _ -> False
    theBook made = case [k | k <- Map.keys (mFiles made), ".pdf" `isSuffixOf` k] of
      k : _ -> k
      [] -> ""
    -- the PDF of the book beside die.pdf
    pdfOf' folder made = pdfOf folder made {mFiles = Map.filterWithKey (\k _ -> not ("die.pdf" `isSuffixOf` k)) (mFiles made)}
    -- each shape, whether it has a line and whether it has a radius
    shapesOfSheet =
      [ ("windows = [\"moon\"]\n", True, False),
        ("outline = \"small\"\n", True, False),
        ("corner-radius = \"5mm\"\ncorners = \"all\"\n", False, True),
        ("corner-radius = \"5mm\"\ncorners = \"all\"\nwindows = [\"moon\"]\n", True, True)
      ]
