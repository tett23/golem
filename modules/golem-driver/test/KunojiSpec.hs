{- | The kunojiten of extensions/kunoji.emet (root ADR 0604): an inline
command that a project copies into its functions/ and that returns the
two characters 〳〵, or 〴〵 with the positional argument voiced.
-}
module KunojiSpec (kunojiTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble (Book (..))
import Golem.Doc.IR
import Golem.Driver
import Golem.Project (ProjectFailure (..))
import Golem.Syntax
import Support
import System.Directory (doesDirectoryExist, listDirectory)
import System.FilePath (makeRelative, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The library of the repository, from the directory of golem-driver.
extensionsDir :: FilePath
extensionsDir = "../../extensions"

-- | kunoji.emet as a project puts it in functions/.
libraryFiles :: IO [(FilePath, BS.ByteString)]
libraryFiles = (\b -> [("functions/kunoji.emet", b)]) <$> BS.readFile (extensionsDir </> "kunoji.emet")

-- | Every chapter imports the command, so that two chapters differ only in their text.
imports :: Text
imports = "@import functions/kunoji.emet { kunoji }\n\n"

-- | The files a build of a chapter wrote under build/, with their bytes, and the diagnostics.
builtFiles :: BS.ByteString -> Text -> IO ([(FilePath, BS.ByteString)], [Diagnostic])
builtFiles style source = withSystemTempDirectory "golem-0604" $ \tmp -> do
  files <- libraryFiles
  writeProject tmp (miniManifest <> "\n[targets.html]\n\n[targets.text]\n") style (imports <> source) (fakeFontFiles <> files)
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetHtml, TargetText], optFonts = fakeProvider}
  written <- filesUnder (tmp </> "build")
  contents <- mapM (\p -> (makeRelative tmp p,) <$> BS.readFile p) written
  pure (contents, brDiagnostics r)

-- | The files under a directory, sorted.
filesUnder :: FilePath -> IO [FilePath]
filesUnder dir = do
  names <- sort <$> listDirectory dir
  concat <$> mapM (entry . (dir </>)) names
  where
    entry p = do
      isDir <- doesDirectoryExist p
      if isDir then filesUnder p else pure [p]

-- | The codes of the diagnostics, without the notice of no style.toml.
allCodes :: [Diagnostic] -> [Text]
allCodes ds = [c | d <- ds, let DiagnosticCode c = diagCode d, c /= "G03023"]

{- | Two chapters, one with the command and one with the characters
written as text, write the same PDF, HTML and plain text. The instance ID
of a PDF (the second element of its /ID) is a hash of the whole input, the
manuscript included, so it differs and is left out of the comparison.
-}
sameOutput :: BS.ByteString -> Text -> Text -> Assertion
sameOutput style withCommand written = do
  (a, da) <- builtFiles style withCommand
  (b, db) <- builtFiles style written
  allCodes da @?= []
  allCodes db @?= []
  map fst a @?= map fst b
  assertBool "the build wrote no PDF" (any ((".pdf" `T.isSuffixOf`) . T.pack . fst) a)
  forM_ (zip a b) $ \((p, x), (_, y)) -> assertBool (p <> " differs") (withoutInstanceId x == withoutInstanceId y)

-- | The bytes of a PDF with the second element of its /ID as zeros; other bytes as they are.
withoutInstanceId :: BS.ByteString -> BS.ByteString
withoutInstanceId bytes = case BS.breakSubstring "/ID [<" bytes of
  (before, rest)
    | not (BS.null rest) ->
        let (first, second) = BS.breakSubstring "> <" rest
            (instanceId, rest') = BS.break (== 0x3e) (BS.drop 3 second)
         in if BS.null second then bytes else before <> first <> "> <" <> BS.replicate (BS.length instanceId) 0x30 <> rest'
  _ -> bytes

-- | The texts of the lines of a horizontal layout of the chapter.
linesOf :: BS.ByteString -> Text -> IO [Text]
linesOf style source = do
  files <- libraryFiles
  r <- layoutMini style (imports <> source) (fakeFontFiles <> files)
  either (assertFailure . show . map (\d -> (diagCode d, diagMessage d))) (pure . lineTexts . snd) r

-- | The evaluated paragraphs of the chapter as texts, and the diagnostics; a failed evaluation gives no paragraphs.
evaluated :: Text -> IO ([Text], [Diagnostic])
evaluated source = withSystemTempDirectory "golem-0604-eval" $ \tmp -> do
  files <- libraryFiles
  writeProject tmp miniManifest horizontalStyle (imports <> source) (fakeFontFiles <> files)
  evaluateProject Dev tmp >>= \case
    Left f -> pure ([], pfDiagnostics f)
    Right e ->
      let blocks = maybe [] (concatMap docBlocks . bookDocs) (evBook e)
       in pure ([T.concat [t | Text _ t <- is] | Block _ _ _ (Paragraph _ is) <- blocks], evDiagnostics e)

-- | horizontalStyle with lines of 6 characters, so that a short paragraph reaches the end of the line.
sixCharacters :: BS.ByteString
sixCharacters = replaceIn "characters = 12" "characters = 6" horizontalStyle

kunojiTests :: TestTree
kunojiTests =
  testGroup
    "the kunojiten of extensions/kunoji.emet (root ADR 0604)"
    [ testCase "root ADR 0604 I1: いよいよ[kunoji] gives the same PDF, HTML and text as いよいよ〳〵" $
        sameOutput horizontalStyle "いよいよ[kunoji]\n" "いよいよ〳〵\n",
      testCase "root ADR 0604 I1: [kunoji] alone and in vertical text gives the same output as 〳〵" $ do
        sameOutput horizontalStyle "[kunoji]\n" "〳〵\n"
        sameOutput pdfStyle "いよいよ[kunoji]\n" "いよいよ〳〵\n",
      testCase "root ADR 0604 I2: さまざま[kunoji voiced] gives the same PDF, HTML and text as さまざま〴〵" $ do
        sameOutput horizontalStyle "さまざま[kunoji voiced]\n" "さまざま〴〵\n"
        sameOutput pdfStyle "さまざま[kunoji voiced]\n" "さまざま〴〵\n",
      testCase "root ADR 0604 I3: the two characters stay on one line where the second would overflow" $
        forM_ [("[kunoji]", "〳〵"), ("[kunoji voiced]", "〴〵")] $ \(call, chars) ->
          forM_ [0 .. 6 :: Int] $ \n -> do
            let lead = T.replicate n "あ"
            ls <- linesOf sixCharacters (lead <> call <> "\n")
            (n, concat [T.chunksOf 1 l | l <- ls]) @?= (n, T.chunksOf 1 (lead <> chars))
            assertBool (show (n, ls)) (any (chars `T.isInfixOf`) ls),
      testCase "root ADR 0604 I3: where the second character would overflow, the first goes to the next line with it, as with the characters written" $ do
        ls <- linesOf sixCharacters "あいうえお[kunoji]\n"
        ls @?= ["あいうえお", "〳〵"]
        written <- linesOf sixCharacters "あいうえお〳〵\n"
        ls @?= written,
      testCase "root ADR 0604 I4: [kunoji foo] outputs nothing and gives one G02352" $ do
        (ps, ds) <- evaluated "前[kunoji foo]後\n"
        length [d | d <- ds, diagCode d == DiagnosticCode "G02352"] @?= 1
        [diagSeverity d | d <- ds, diagCode d == DiagnosticCode "G02352"] @?= [Error]
        assertBool (show ps) (all (\p -> not ("〳" `T.isInfixOf` p || "〴" `T.isInfixOf` p || "〵" `T.isInfixOf` p)) ps),
      testCase "root ADR 0604 I4: voiced with another argument, and voiced written twice, give one G02352 each" $
        forM_ ["[kunoji voiced foo]", "[kunoji foo voiced]", "[kunoji voiced voiced]", "[kunoji Voiced]"] $ \call -> do
          (ps, ds) <- evaluated ("前" <> call <> "後\n")
          (call, length [d | d <- ds, diagCode d == DiagnosticCode "G02352"]) @?= (call, 1)
          assertBool (show ps) (all (\p -> not ("〵" `T.isInfixOf` p)) ps),
      testCase "root ADR 0604 I1, I2: [kunoji] and [kunoji voiced] give no diagnostics" $ do
        (ps, ds) <- evaluated "いよいよ[kunoji]、さまざま[kunoji voiced]\n"
        ps @?= ["いよいよ〳〵、さまざま〴〵"]
        allCodes ds @?= []
    ]
