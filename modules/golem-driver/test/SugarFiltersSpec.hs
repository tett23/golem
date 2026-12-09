{- | The sample filters of extensions/ that add sugar syntax with Emet
(root ADR 0603): numbers (number-sugar.emet), rubies (ruby-sugar.emet)
and emoji (emoji-sugar.emet). A project copies them into its functions/
and names them in [[filters]] of manifest.toml.
-}
module SugarFiltersSpec (sugarFiltersTests) where

import Control.Monad (forM, forM_)
import Data.Char (isDigit)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR
import Golem.Driver
import Data.Set qualified as Set
import Golem.Emet (SourceProblem (..), loadProgram, programModInfos, programRequirements)
import Golem.Emet.Check (FunInfo (..), ModInfo (..))
import Golem.Emet.Types (Req (..), Row (..), Scheme (..), Ty (..))
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Syntax
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The library of the repository, from the directory of golem-driver.
extensionsDir :: FilePath
extensionsDir = "../../extensions"

-- | The files of extensions/ that the filters use, as a project puts them in functions/.
libraryFiles :: IO [(FilePath, BS.ByteString)]
libraryFiles = forM ["number-sugar.emet", "ruby-sugar.emet", "emoji-sugar.emet", "emoji.emet", "emoji-names.emet"] $ \f -> ("functions" </> f,) <$> BS.readFile (extensionsDir </> f)

-- | A filter of extensions/: the name of its file and of the filter.
data Sugar = NumberSugar | RubySugar | EmojiSugar
  deriving stock (Eq, Show, Enum, Bounded)

sugarName :: Sugar -> Text
sugarName = \case
  NumberSugar -> "number-sugar"
  RubySugar -> "ruby-sugar"
  EmojiSugar -> "emoji-sugar"

-- | The lines of [[filters]] for the filters, in order.
filtersToml :: [Sugar] -> Text
filtersToml = T.concat . map (\s -> "\n[[filters]]\nfunction = \"functions/" <> sugarName s <> ".emet\"\nfilter = \"" <> sugarName s <> "\"\nfiles = [\"a.gm\"]\n")

-- | The evaluated blocks of a.gm with the filters, and the diagnostics.
evaluatedWith :: [Sugar] -> Text -> IO ([Block], [Diagnostic])
evaluatedWith sugars source = (\(bs, ds, _) -> (bs, ds)) <$> evaluatedAt sugars source

-- | 'evaluatedWith' with the FileId of a.gm.
evaluatedAt :: [Sugar] -> Text -> IO ([Block], [Diagnostic], FileId)
evaluatedAt sugars source = withSystemTempDirectory "golem-0603" $ \tmp -> do
  files <- libraryFiles
  writeProject tmp (miniManifest <> TE.encodeUtf8 (filtersToml sugars)) "" source files
  e <- evaluateProject Dev tmp >>= either (\f -> assertFailure (show (pfDiagnostics f)) >> fail "unreachable") pure
  let found = [(fid, r) | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == "a.gm", Just r <- [Map.lookup fid (evResults e)]]
  pure (concat [docBlocks (erDocument r) | (_, r) <- found], evDiagnostics e, maybe (FileId 0) fst (safeHead found))
  where
    safeHead = \case
      x : _ -> Just x
      [] -> Nothing

-- | The range in bytes of the first occurrence of a text in a source of a.gm (root ADR 0608).
rangeIn :: FileId -> Text -> Text -> SrcSpan
rangeIn fid source needle =
  let start = BS.length (TE.encodeUtf8 (fst (T.breakOn needle source)))
   in mkSpan fid start (start + BS.length (TE.encodeUtf8 needle))

{- | The blocks without their positions and the numbers of their notes: a
node a filter makes takes the top of the file (root ADR 0603 I2), and a
note it makes has no number until the assembly numbers every note again
(renumberNotes of golem-assemble).
-}
positionless :: [Block] -> Text
positionless = noteNumbers "Endnote (" . noteNumbers "Sidenote (" . noteNumbers "Note (" . blankAfter "spanEnd = " . blankAfter "spanStart = " . noRuleRow . T.pack . show
  where
    -- a sugar filter is a filter of Emet: a | table it rebuilds has no rule row (root ADR 0637)
    noRuleRow = T.replace "tableRuleRow = True" "tableRuleRow = False"
    blankAfter key t = case T.splitOn key t of
      first : rest -> T.intercalate key (first : map (T.dropWhile isDigit) rest)
      [] -> t
    noteNumbers key t = case T.splitOn key t of
      first : rest -> T.intercalate key (first : map afterSpan rest)
      [] -> t
    afterSpan c = case T.breakOn "}) " c of
      (a, b) | not (T.null b) -> a <> "}) " <> T.dropWhile isDigit (T.drop 3 b)
      _ -> c

codes :: Text -> [Diagnostic] -> [Diagnostic]
codes c = filter ((== DiagnosticCode c) . diagCode)

-- | The codes of the diagnostics, without the notice of no style.toml.
allCodes :: [Diagnostic] -> [Text]
allCodes ds = [c | d <- ds, let DiagnosticCode c = diagCode d, c /= "G03023"]

-- | The inlines of the paragraphs.
inlinesIn :: [Block] -> [[Inline]]
inlinesIn bs = [is | Block _ _ _ (Paragraph _ is) <- bs]

-- | The texts of the paragraphs, a paragraph a text.
paragraphTexts :: [Block] -> [Text]
paragraphTexts bs = [T.concat [t | Text _ t <- is] | is <- inlinesIn bs]

-- | A source with a filter and another without it give the same blocks but for the positions, and no diagnostics.
sameAs :: [Sugar] -> Text -> [Sugar] -> Text -> Assertion
sameAs withSugar sugared without explicit = do
  (a, da) <- evaluatedWith withSugar sugared
  (b, db) <- evaluatedWith without explicit
  (sugared, allCodes da) @?= (sugared, [])
  allCodes db @?= []
  positionless a @?= positionless b

sugarFiltersTests :: TestTree
sugarFiltersTests =
  testGroup
    "sugar syntax with the Emet filters of extensions/ (root ADR 0603)"
    [ testCase "root ADR 0603 I1: without a filter, 令和##6##年 is text as it is written" $ do
        (bs, ds) <- evaluatedWith [] "令和##6##年\n"
        paragraphTexts bs @?= ["令和##6##年"]
        allCodes ds @?= [],
      testCase "root ADR 0603 I2: 令和##6##年 with the number filter is 令和[number-text 6]年" $
        sameAs [NumberSugar] "令和##6##年##10##月##16##日\n" [] "令和[number-text 6]年[number-text 10]月[number-text 16]日\n",
      testCase "root ADR 0603 I2: ##N:S## is [number-text N style=S] for each built-in style" $
        forM_ ["tcy", "kanji", "kanji-digits"] $ \st ->
          forM_ ["0", "17", "2027", "0.1", "0.10", "1.0", "12.5"] $ \n ->
            sameAs [NumberSugar] ("前##" <> n <> ":" <> st <> "##後\n") [] ("前[number-text " <> n <> " style=" <> st <> "]後\n"),
      testCase "root ADR 0603 I2: equivalent decimals and the ends of int64 are as [number-text]" $ do
        forM_ ["0", "0.1", "0.10", "1.0", "1.5", "9223372036854775807", "0.000000000000000001", "0.5000000000000000000", "0.0000000000000000005"] $ \n ->
          sameAs [NumberSugar] ("a##" <> n <> "##b\n") [] ("a[number-text " <> n <> "]b\n"),
      testCase "root ADR 0603 I2: the number filter reaches headings, list items, definitions, table cells, notes, kenten and links" $
        sameAs
          [NumberSugar]
          "# 第##1##章\n\n- ##2##つ目\n\n= 用語##3##\n  説明##4##\n\n| ##5## | a |\n|---|---|\n| b | ##6## |\n\n本文[note: 注##7##]、[kenten: ##8##]、[link \"https://example.com/\": ##9##]\n"
          []
          "# 第[number-text 1]章\n\n- [number-text 2]つ目\n\n= 用語[number-text 3]\n  説明[number-text 4]\n\n| [number-text 5] | a |\n|---|---|\n| b | [number-text 6] |\n\n本文[note: 注[number-text 7]]、[kenten: [number-text 8]]、[link \"https://example.com/\": [number-text 9]]\n",
      testCase "root ADR 0603 I3: 東京((とうきょう)) is a ruby of 東京 read とうきょう, as [ruby とうきょう: 東京]" $
        sameAs [RubySugar] "東京((とうきょう))へ行く。\n" [] "[ruby とうきょう: 東京]へ行く。\n",
      testCase "root ADR 0603 I3: the base is the longest run of kanji before ((, and nothing else changes" $ do
        sameAs [RubySugar] "新しい東京((とうきょう))\n" [] "新しい[ruby とうきょう: 東京]\n"
        sameAs [RubySugar] "人々((ひとびと))と〆切((しめきり))と三ヶ月((さんかげつ))\n" [] "[ruby ひとびと: 人々]と[ruby しめきり: 〆切]と[ruby さんかげつ: 三ヶ月]\n"
        sameAs [RubySugar] "A漢字((かんじ))B\n" [] "A[ruby かんじ: 漢字]B\n",
      testCase "root ADR 0603 I4: :tada: with the emoji filter is as [emoji: ...]" $
        sameAs [EmojiSugar] "完成 :tada:\n" [] "@import functions/emoji.emet { emoji }\n\n[emoji: 完成 :tada:]\n",
      testCase "root ADR 0603 I4: colons next to letters or digits are no shortcode, as in emoji" $ do
        (bs, ds) <- evaluatedWith [EmojiSugar] "時刻は 12:30:00、a:tada:b、:+1::-1:\n"
        paragraphTexts bs @?= ["時刻は 12:30:00、a:tada:b、👍👎"]
        allCodes ds @?= [],
      testCase "root ADR 0603 I5: code blocks, [code: ...], rubies and tate-chu-yoko keep the sugar" $ do
        let source = "```\n##6## 東京((とうきょう)) :tada:\n```\n\n[code: ##6## 東京((とうきょう)) :tada:]\n\n[ruby よみ: 漢字((かんじ))##6##:tada:]\n\n[tcy: ##1##]\n"
        (filtered, ds) <- evaluatedWith [minBound .. maxBound] source
        (plain, _) <- evaluatedWith [] source
        allCodes ds @?= []
        positionless filtered @?= positionless plain,
      testCase "root ADR 0603 I6: a number sugar of a wrong form stays as written with one G02350 each" $ do
        forM_ ["##012##", "##1.2.3##", "##1.##", "##12年", "##17:##", "##17:Tcy##", "##17: tcy##"] $ \bad -> do
          let source = "前" <> bad <> "後\n"
          (bs, ds, fid) <- evaluatedAt [NumberSugar] source
          (bad, paragraphTexts bs) @?= (bad, ["前" <> bad <> "後"])
          (bad, length (codes "G02350" ds), length (allCodes ds)) @?= (bad, 1, 1)
          -- at the range written up to where the sugar ends (root ADR 0608)
          let written = if "##" `T.isSuffixOf` T.drop 2 bad then bad else bad <> "後"
          (bad, map diagSpan (codes "G02350" ds)) @?= (bad, [rangeIn fid source written])
        (_, ds) <- evaluatedWith [NumberSugar] "a ##012## と ##012## と ##3##\n"
        length (codes "G02350" ds) @?= 2,
      testCase "root ADR 0603 I6: ## not followed by an ASCII digit is no number sugar" $ do
        (bs, ds) <- evaluatedWith [NumberSugar] "C## と a####b と ##見出し## と ##１２##\n"
        paragraphTexts bs @?= ["C## と a####b と ##見出し## と ##１２##"]
        allCodes ds @?= [],
      testCase "root ADR 0603 I6: a ruby sugar without a kanji base or a reading stays with one G02351 each" $ do
        forM_ ["かな((よみ))", "漢字(())", "((よみ))"] $ \bad -> do
          let source = "あ" <> bad <> "い\n"
          (bs, ds, fid) <- evaluatedAt [RubySugar] source
          (bad, paragraphTexts bs) @?= (bad, ["あ" <> bad <> "い"])
          (bad, length (codes "G02351" ds), length (allCodes ds)) @?= (bad, 1, 1)
          -- at the range from (( to )) (root ADR 0608)
          (bad, map diagSpan (codes "G02351" ds)) @?= (bad, [rangeIn fid source (T.dropWhile (/= '(') bad)])
        (bs, ds) <- evaluatedWith [RubySugar] "漢字((かんじ\n"
        paragraphTexts bs @?= ["漢字((かんじ"]
        allCodes ds @?= [],
      testCase "root ADR 0603 I6: an unknown emoji shortcode stays with one G02348 each" $ do
        let source = "完成 :tada: と :nosuchname: と :nosuchname:\n"
        (bs, ds, fid) <- evaluatedAt [EmojiSugar] source
        paragraphTexts bs @?= ["完成 🎉 と :nosuchname: と :nosuchname:"]
        length (codes "G02348" ds) @?= 2
        -- each at its range (root ADR 0608)
        let at n =
              let start = BS.length (TE.encodeUtf8 (T.intercalate ":nosuchname:" (take (n + 1) (T.splitOn ":nosuchname:" source))))
               in mkSpan fid start (start + BS.length (TE.encodeUtf8 ":nosuchname:"))
        map diagSpan (codes "G02348" ds) @?= [at 0, at 1],
      testCase "root ADR 0603: the ruby and emoji filters use no effect of the driver, and the number filter only command (root ADR 0608)" $ do
        files <- libraryFiles
        let table = Map.fromList (zip (map fst files) (zip (map FileId [1 ..]) (map snd files)))
            source p = pure (maybe (Left MissingFile) Right (Map.lookup p table))
        (ds, program) <- loadProgram source ["functions/number-sugar.emet", "functions/ruby-sugar.emet", "functions/emoji-sugar.emet"]
        [d | d <- ds, diagSeverity d == Error] @?= []
        case program of
          Nothing -> assertFailure "no program"
          Just p -> do
            programRequirements p @?= []
            let requirementsOf path name = case Map.lookup name . miFuns =<< Map.lookup path (programModInfos p) of
                  Just fi -> let Scheme _ (Row lead _) ty = fiScheme fi in Just (Set.toList (lead <> arrows ty))
                  Nothing -> Nothing
                arrows = \case
                  TF _ (Row reqs _) next -> reqs <> arrows next
                  _ -> Set.empty
            requirementsOf "functions/number-sugar.emet" "numberSugar" @?= Just [ReqCommand]
            requirementsOf "functions/ruby-sugar.emet" "rubySugar" @?= Just []
            requirementsOf "functions/emoji-sugar.emet" "emojiSugar" @?= Just []
    ]
