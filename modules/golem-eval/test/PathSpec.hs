{- | The paths of the manuscript (root ADR 0525): @path and the @style
before it, the number the semantic IR keeps, the table of the shapes of
the file the evaluation gives with it, the paths a plugin and a filter
declare, and the diagnostics G02321 to G02328.
-}
module PathSpec (tests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.Cbor (encodeDocument)
import Golem.Doc.IR
import Golem.Eval.File.Block (evalFile)
import Golem.Eval.File.Context (EvalContext (..), EvalResult (..), PluginBlockCommand (..), PluginHook (..), noPlugins)
import Golem.Parser (parseAst)
import Golem.Project.PathData (Path, pathUnit, readStylePath)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (FrameXFrom (..), GradientDef (..), PathDef (..), Style (..))
import Golem.Syntax
import Hedgehog (Gen, forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Support
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

{- | Blocks with paths declared at any depth (root ADR 0743 I2), and the
number of those whose data is path data.
-}
genDeclared :: Int -> Gen ([Block], Int)
genDeclared depth = do
  parts <- Gen.list (Range.linear 0 4) (genOne depth)
  pure (map fst parts, sum (map snd parts))
  where
    sp = mkSpan (FileId 1) 0 1
    at = Block sp Nothing Nothing
    genOne d =
      Gen.choice
        ( [ pure (at (PathBlock (PathDeclared (PathDecl "M 0 0 L 1 0" "mm" "left" (Just "rule")))), 1),
            pure (at (PathBlock (PathDeclared (PathDecl "M 0 0 Q" "mm" "left" (Just "rule")))), 0),
            pure (at (Paragraph Nothing [Text sp "本文"]), 0)
          ]
            <> if d <= 0
              then []
              else
                [ (\(bs, n) -> (at (QuoteBlock bs), n)) <$> genDeclared (d - 1),
                  (\(bs, n) -> (at (FrameBlock "frame" bs), n)) <$> genDeclared (d - 1),
                  (\(bs, n) -> (at (BulletList [ListItem Nothing bs]), n)) <$> genDeclared (d - 1)
                ]
        )

-- | Whether a block keeps a path in a form with its data, at any depth.
holdsPathData :: [Block] -> Bool
holdsPathData = any (blk . blockBody)
  where
    blk = \case
      PathBlock (PathDeclared _) -> True
      PathBlock (PathPainted _ _) -> True
      BulletList items -> any (holdsPathData . itemBlocks) items
      OrderedList items -> any (holdsPathData . itemBlocks) items
      DefList gs -> any (any holdsPathData . dgDefs) gs
      FigureBlock fig -> holdsPathData (figCaption fig)
      FrameBlock _ bs -> holdsPathData bs
      QuoteBlock bs -> holdsPathData bs
      _ -> False

-- | A context whose style.toml defines the line style rule.
ctx :: EvalContext
ctx = baseCtx {ctxStyle = either (error . show) id (parseStyle (FileId 9) "[line-styles.rule]\nweight = \"1pt\"\n")}

-- | The codes of the diagnostics of a source.
codes :: EvalContext -> Text -> [Text]
codes c = map diagCodeText . fst . evalSource c

-- | The blocks of a source, without their spans.
bodies :: EvalContext -> Text -> [BlockBody]
bodies c = resultBodies . evalResult c

-- | Path data of style.toml in mm, read as golem-project reads it.
inMm :: Text -> Maybe Path
inMm t = case pathUnit Nothing of
  Right u -> either (const Nothing) Just (readStylePath u t)
  Left _ -> Nothing

-- | A plugin whose block command @draw returns a path declared with the data d.
drawing :: Text -> PluginHook
drawing d = noPlugins {phBlocks = Map.fromList [("draw", PluginBlockCommand (\_ _ sp -> Right ([Block sp Nothing Nothing (PathBlock (PathDeclared (PathDecl d "mm" "left" (Just "rule"))))], Map.empty, [])))]}

tests :: TestTree
tests =
  testGroup
    "paths of the manuscript (root ADR 0525)"
    [ testProperty "root ADR 0743 I2: no block keeps path data at any depth, and the numbers left are the keys of the table" $ property $ do
        (bs, valid) <- forAll (genDeclared 3)
        let hook = noPlugins {phApplyFilters = \h _ (Document f _) -> Right (Document f bs, [], h)}
            r = evalResult ctx {ctxPlugins = hook} ""
            out = resultBlocks r
        holdsPathData out === False
        pathNumbers out === [1 .. valid]
        Map.keys (erPaths r) === [1 .. valid],
      testCase "root ADR 0576 I5: a local name wins for two references and stays in its file; root ADR 0547 I2, I3: an unknown key of a gradient is G03136" $ do
        let styleSource =
              "[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n[color.swatches.blue]\ncmyk = [100, 100, 0, 0]\n"
                <> "[gradients.dusk]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"20pt\", \"20pt\"]\n"
                <> "stops = [{ at = 0, color = \"red\" }, { at = 1, color = \"blue\" }]\n"
                <> "[paths.banner]\npath = \"M 0 0 L 20 0 L 20 20 Z\"\nfill = \"gradient:dusk\"\n"
            style = either (error . show) id (parseStyle (FileId 9) styleSource)
            context = ctx {ctxStyle = style}
            definition = "@style-def gradient dusk kind=radial center=\"10pt, 10pt\" radius=5pt stops=\"0:red, 1:blue\"\n"
            filled = "@path d=\"M 0 0 L 20 0 L 20 20 Z\" fill=\"gradient:dusk\"\n"
            resolved = map pdGradient . Map.elems . erPaths
            pathGradient = pdGradient =<< Map.lookup "banner" (stPaths style)
            (ds, a) = evalSource context (definition <> "\n" <> filled <> filled)
            (fileB, _, parseB) = parseAst (FileId 2) filled
            b = evalFile context fileB
        ds @?= []
        (parseB <> erDiagnostics b) @?= []
        resultBodies a @?= [PathBlock (PathNumber 1), PathBlock (PathNumber 2)]
        case resolved a of
          [Just first@RadialGradient {}, Just second] -> first @?= second
          other -> assertFailure ("file-local radial gradient was not used twice: " <> show other)
        case resolved b of
          [Just global@LinearGradient {}] -> pathGradient @?= Just global
          other -> assertFailure ("project linear gradient was not used: " <> show other)
        let invalid = "@style-def gradient dusk kind=radial center=\"10pt, 10pt\" radius=0pt stops=\"0:red, 1:blue\"\n"
        codes context (definition <> definition <> "\n" <> filled) @?= ["G02053"]
        -- a radius of 0 is out of its range (G03143, root ADR 0547)
        codes context (invalid <> definition <> "\n" <> filled) @?= ["G03143", "G02053"]
        codes context "@path d=\"M 0 0 L 20 0 L 20 20 Z\" fill=\"gradient:missing\"\n" @?= ["G02326"]
        codes context "@path d=\"M 0 0 L 20 0 L 20 20\" fill=\"gradient:dusk\"\n" @?= ["G02326"]
        -- root ADR 0547 I2, I3: an unknown key of a gradient is G03136, a stop not written as position:name stays G03006
        codes context ("@style-def gradient dusk kind=radial center=\"10pt, 10pt\" radius=5pt stops=\"0:red, 1:blue\" colour=x\n\n" <> filled) @?= ["G03136"]
        codes context ("@style-def gradient dusk kind=radial center=\"10pt, 10pt\" radius=5pt stops=\"red\"\n\n" <> filled) @?= ["G03006"],
      testCase "root ADR 0793 I6: a gradient of a manuscript whose stops one shading cannot paint is G03435 at its stops, used or not" $ do
        let plates n = T.concat ["[[plate]]\nname = \"P" <> number i <> "\"\nrole = \"spot\"\ncmyk = [0, 0, 0, 65535]\n" | i <- [1 .. n]]
            number = T.pack . show :: Int -> T.Text
            spread name from to = name <> " = { plates = { " <> T.intercalate ", " ["P" <> number i <> " = 65535" | i <- [from .. to]] <> " } }\n"
            styled swatches = ctx {ctxStyle = either (error . show) id (parseStyle (FileId 9) swatches)}
            definition = "@style-def gradient dusk kind=radial center=\"10pt, 10pt\" radius=5pt stops=\"0:a, 1:b\"\n"
            overprints a b = styled ("[color.swatches]\na = { cmyk = [0, 50, 0, 0]" <> a <> " }\nb = { cmyk = [0, 0, 0, 100]" <> b <> " }\n")
        codes (overprints ", overprint-fill = true" "") definition @?= ["G03435"]
        codes (overprints ", overprint-mode = 1" "") definition @?= []
        [codes (styled (plates n <> "[color.swatches]\n" <> spread "a" 1 16 <> spread "b" 17 n)) definition | n <- [32, 33]] @?= [[], ["G03435"]]
        [codes (styled (plates n <> "[color.swatches]\nb = { cmyk = [0, 50, 0, 0] }\n" <> spread "a" 1 n)) definition | n <- [28, 29]] @?= [[], ["G03435"]]
        let (ds, _) = evalSource (overprints ", overprint-fill = true" "") definition
        [T.take 5 (T.drop (spanStart (diagSpan d)) definition) | d <- ds] @?= ["stops"],
      testCase "root ADR 0583 I1, I3, A1: a typed path fill has the legacy gradient's path table and IR" $ do
        let styleSource =
              "[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n[color.swatches.blue]\ncmyk = [100, 100, 0, 0]\n"
                <> "[gradients.dusk]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"20pt\", \"20pt\"]\n"
                <> "stops = [{ at = 0, color = \"red\" }, { at = 1, color = \"blue\" }]\n"
            c = ctx {ctxStyle = either (error . show) id (parseStyle (FileId 9) styleSource)}
            path = "@path d=\"M 0 0 L 20 0 L 20 20 Z\" fill="
            bound = "@set paint = PathFill.Gradient(:dusk)\n"
            (legacyDs, legacy) = evalSource c (path <> "\"gradient:dusk\"\n")
            (inlineDs, inline) = evalSource c (path <> "[= PathFill.Gradient(:dusk)]\n")
            (boundDs, fromVariable) = evalSource c (bound <> path <> "[= paint]\n")
        (legacyDs, inlineDs, boundDs) @?= ([], [], [])
        assertBool "the recorded gradient is resolved" (any (isJust . pdGradient) (erPaths legacy))
        erPaths inline @?= erPaths legacy
        erPaths fromVariable @?= erPaths legacy
        resultBodies inline @?= resultBodies legacy
        resultBodies fromVariable @?= resultBodies legacy
        codes c (path <> "[= Kenten.Dot]\n") @?= ["G02326"]
        codes c (path <> "[= PathFill.Gradient(\"dusk\")]\n") @?= ["G02001"],
      testCase "root ADR 0583 I2, I3: Symbol names select frames, masters, separators, and local styles" $ do
        let c =
              ctx
                { ctxStyle =
                    either (error . show) id $
                      parseStyle (FileId 9) "[frames.quote]\nx = \"5mm\"\ny = \"8mm\"\nwidth = \"15mm\"\nheight = \"17mm\"\n[masters.first]\n[separators.rule]\nkind = \"blank\"\nlines = 1\n"
                }
            sample prefix =
              "@style-def paragraph "
                <> prefix
                <> "notice indent=0zw\n\n"
                <> "@master "
                <> prefix
                <> "first\n\n"
                <> "@frame "
                <> prefix
                <> "quote\n  本文\n\n"
                <> "@separator "
                <> prefix
                <> "rule\n\n"
                <> "@style "
                <> prefix
                <> "notice\n本文\n"
            (legacyDs, legacy) = evalSource c (sample "")
            (typedDs, typed) = evalSource c (sample ":")
            names r =
              ( [n | MasterBlock n <- resultBodies r],
                [n | FrameBlock n _ <- resultBodies r],
                [n | Separator n <- resultBodies r],
                [styleRefName n | Paragraph (Just n) _ <- resultBodies r]
              )
        legacyDs @?= []
        typedDs @?= []
        names typed @?= (["first"], ["quote"], ["rule"], ["notice"])
        names typed @?= names legacy,
      testCase "root ADR 0579 I2, I3, I4: a declared fill obeys the visible definition and order" $ do
        let styleSource =
              "[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n[color.swatches.blue]\ncmyk = [100, 100, 0, 0]\n"
                <> "[gradients.dusk]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"20pt\", \"20pt\"]\n"
                <> "stops = [{ at = 0, color = \"red\" }, { at = 1, color = \"blue\" }]\n"
            style = either (error . show) id (parseStyle (FileId 9) styleSource)
            prefix = "@style-def gradient dusk kind=radial center=\"10pt, 10pt\" radius=5pt stops=\"0:red, 1:blue\"\n\n"
            painted path name = PluginBlockCommand (\_ _ sp -> Right ([Block sp Nothing Nothing (PathBlock (PathPainted (PathDecl path "pt" "left" Nothing) name))], Map.empty, []))
            closed = "M 0 0 L 20 0 L 20 20 Z"
            plugin = noPlugins {phBlocks = Map.fromList [("draw", painted closed "dusk"), ("missing", painted closed "missing"), ("open", painted "M 0 0 L 20 0" "dusk")]}
            c = ctx {ctxStyle = style, ctxPlugins = plugin}
            (ds, r) = evalSource c (prefix <> "@draw\n\n@missing\n\n@open\n\n@draw\n")
        map diagCodeText ds @?= ["G02326", "G02326"]
        map (spanStart . diagSpan) ds @?= [T.length prefix + 7, T.length prefix + 17]
        resultBodies r @?= [PathBlock (PathNumber 1), PathBlock (PathNumber 2)]
        case map pdGradient (Map.elems (erPaths r)) of
          [Just first@RadialGradient {}, Just second] -> first @?= second
          other -> assertFailure (show other),
      testCase "root ADR 0525 I8: @path leaves its number in the semantic IR and its coordinates in the table of the file" $ do
        let r = evalResult ctx "@style rule\n@path d=\"M 20 40 L 190 40\"\n"
        resultBodies r @?= [PathBlock (PathNumber 1)]
        erPaths r @?= Map.fromList [(1, PathDef (inMm "M 20 40 L 190 40") FromLeft (Just "rule") Nothing Nothing Map.empty [])]
        (pdPath <$> Map.lookup 1 (erPaths r)) /= Just Nothing @? "the table holds the coordinates",
      testCase "root ADR 0583 I2: a Symbol selects a path's line style" $ do
        let source = "@style :rule\n@path d=\"M 0 0 L 1 1\"\n"
        codes ctx source @?= []
        fmap pdLineStyle (erPaths (evalResult ctx source)) @?= Map.singleton 1 (Just "rule"),
      testCase "root ADR 0515 I1: a @path after a @style with an indented body is G02097 once and puts out nothing" $ do
        let source = "@style rule\n@path d=\"M 20 40 L 190 40\"\n  一\n"
        filter (== "G02097") (codes ctx source) @?= ["G02097"]
        bodies ctx source @?= [],
      testCase "root ADR 0525 I8: the CBOR of the semantic IR of a chapter with @path has no coordinates of it" $ do
        let r = evalResult ctx "本文。\n\n@style rule\n@path d=\"M 123.25 456.5 L 190 40\"\n"
            bytes = encodeDocument (erDocument r)
        BS.isInfixOf (TE.encodeUtf8 "123.25") bytes @?= False
        BS.isInfixOf (TE.encodeUtf8 "M ") bytes @?= False,
      testCase "root ADR 0525 I8: the paths of a file are numbered from 1 in the order of the evaluation" $ do
        bodies ctx "@style rule\n@path d=\"M 0 0 L 1 0\"\n\n@style rule\n@path d=\"M 0 0 L 0 1\" unit=pt x-from=outside\n"
          @?= [PathBlock (PathNumber 1), PathBlock (PathNumber 2)]
        fmap pdXFrom (erPaths (evalResult ctx "@style rule\n@path d=\"M 0 0 L 0 1\" unit=pt x-from=outside\n")) @?= Map.fromList [(1, FromOutside)],
      testCase "root ADR 0525 I8: a path a plugin declares takes a number, and the IR keeps the number alone" $ do
        let r = evalResult ctx {ctxPlugins = drawing "M 0 0 L 10 0"} "@draw\n"
        resultBodies r @?= [PathBlock (PathNumber 1)]
        Map.keys (erPaths r) @?= [1],
      testCase "root ADR 0525 I8: a path a filter declares takes the number after those of the evaluation" $ do
        let hook = noPlugins {phApplyFilters = \h _ (Document f bs) -> Right (Document f (bs <> [Block (mkSpan f 0 1) Nothing Nothing (PathBlock (PathDeclared (PathDecl "M 0 0 L 5 5" "mm" "left" (Just "rule"))))]), [], h)}
            r = evalResult ctx {ctxPlugins = hook} "@style rule\n@path d=\"M 0 0 L 1 0\"\n"
        resultBodies r @?= [PathBlock (PathNumber 1), PathBlock (PathNumber 2)]
        Map.keys (erPaths r) @?= [1, 2],
      testCase "root ADR 0525 I9: @path without @style is G02322 once, a warning, and the path is put" $ do
        codes ctx "@path d=\"M 0 0 L 1 0\"\n" @?= ["G02322"]
        bodies ctx "@path d=\"M 0 0 L 1 0\"\n" @?= [PathBlock (PathNumber 1)],
      testCase "root ADR 0525 I9: a subpath of length 0 is G02327 once, and the path is not put" $ do
        codes ctx "@style rule\n@path d=\"M 0 0 L 0 0\"\n" @?= ["G02327"]
        bodies ctx "@style rule\n@path d=\"M 0 0 L 0 0\"\n" @?= [],
      testCase "root ADR 0525 I9: G02327 once for each subpath of length 0" $
        codes ctx "@style rule\n@path d=\"M 0 0 L 0 0 M 1 1 L 2 2 M 3 3 L 3 3\"\n" @?= ["G02327", "G02327"],
      testCase "root ADR 0525 I9: two arguments but d, unit and x-from are G02324 twice, and the path is put" $ do
        codes ctx "@style rule\n@path d=\"M 0 0 L 1 0\" x=1 y=2\n" @?= ["G02324", "G02324"]
        bodies ctx "@style rule\n@path d=\"M 0 0 L 1 0\" x=1 y=2\n" @?= [PathBlock (PathNumber 1)],
      testCase "root ADR 0525 I9: a line style [line-styles] does not have is G02321 once, without G02322" $ do
        codes ctx "@style none-such\n@path d=\"M 0 0 L 1 0\"\n" @?= ["G02321"]
        fmap pdLineStyle (erPaths (evalResult ctx "@style none-such\n@path d=\"M 0 0 L 1 0\"\n")) @?= Map.fromList [(1, Nothing)],
      testCase "root ADR 0525 I9: @path without d is G02323 once, and nothing is put" $ do
        codes ctx "@style rule\n@path unit=mm\n" @?= ["G02323"]
        bodies ctx "@style rule\n@path unit=mm\n" @?= [],
      testCase "root ADR 0525 I9: a d that is no path data is G02325 once" $ do
        codes ctx "@style rule\n@path d=\"M 0 0 Q 1 1\"\n" @?= ["G02325"]
        bodies ctx "@style rule\n@path d=\"M 0 0 Q 1 1\"\n" @?= [],
      testCase "root ADR 0525 I9: a wrong unit and a wrong x-from are G02326 once each" $ do
        codes ctx "@style rule\n@path d=\"M 0 0 L 1 0\" unit=cm\n" @?= ["G02326"]
        codes ctx "@style rule\n@path d=\"M 0 0 L 1 0\" x-from=up\n" @?= ["G02326"]
        codes ctx "@style rule\n@path d=\"M 0 0 L 1 0\" unit=cm x-from=up\n" @?= ["G02326", "G02326"]
        bodies ctx "@style rule\n@path d=\"M 0 0 L 1 0\" unit=cm\n" @?= [],
      testCase "root ADR 0525 I9: a named argument of the @style of a @path is G02328 for each, and left out" $ do
        codes ctx "@style rule weight=2pt color=red\n@path d=\"M 0 0 L 1 0\"\n" @?= ["G02328", "G02328"]
        fmap pdLineStyle (erPaths (evalResult ctx "@style rule weight=2pt\n@path d=\"M 0 0 L 1 0\"\n")) @?= Map.fromList [(1, Just "rule")],
      testCase "root ADR 0525 I9: a path a plugin declares with a d that is no path data is G02325 once, at the call" $ do
        let (ds, r) = evalSource ctx {ctxPlugins = drawing "M 0 0 Q"} "本文。\n\n@draw\n"
        [(diagCodeText d, spanStart (diagSpan d)) | d <- ds] @?= [("G02325", 11)]
        resultBodies r @?= [Paragraph Nothing [Text (mkSpan (FileId 1) 0 9) "本文。"]]
    ]
