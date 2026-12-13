-- | The PDF/X-4 file-conformance checker and its rule ledger (golem-pdf ADR 0017).
module X4ValidateSpec (x4ValidateTests) where

import Codec.Compression.Zlib qualified as Z
import Control.Monad (forM_, unless)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.List (nub, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Pdf (reasonText, verifyPdf, x4Ledger, x4Reason, x4Rule, x4Unchecked)
import Golem.Pdf.Writer (registeredConditions)
import Golem.Pdf.X4.Ledger
import Golem.Pdf.X4.Validate
import Test.Tasty
import Test.Tasty.HUnit
import X4Pdf

ledgerDir :: FilePath
ledgerDir = "../../docs/golem-pdf/x4-ledger"

withLedger :: (Ledger -> Assertion) -> Assertion
withLedger k = loadLedger ledgerDir >>= either (assertFailure . T.unpack) k

none :: Callers
none = Callers [] []

-- | The rows whose implementation is complete (Golem.Pdf.X4.Validate), and the reading of the file.
completeRows :: [Text]
completeRows =
  [ "X4-READ-01",
    "X4-ENCRYPT-01",
    "X4-FILES-01",
    "X4-FILES-02",
    "X4-FILES-04",
    "X4-POSTSCRIPT-01",
    "X4-POSTSCRIPT-02",
    "X4-PRESENT-01",
    "X4-PRESENT-02",
    "X4-XFA-01",
    "X4-DECL-03",
    "X4-PAGE-01",
    "X4-PAGE-02",
    "X4-PAGE-03",
    "X4-PAGE-04",
    "X4-PAGE-05",
    "X4-XMP-01",
    "X4-DECL-01",
    "X4-TRAPPED-01",
    "X4-XMP-14",
    "X4-INTENT-07",
    "X4-IDX-6.4.2.1-11"
  ]

-- | The ledger with only these file rules, and every row of the other kinds.
only :: [Text] -> Ledger -> Ledger
only ids l = l {ledgerRules = [r | r <- ledgerRules l, ruleKind r /= FileRule || ruleId r `elem` ids]}

outcomeOf :: Text -> Validation -> Maybe Outcome
outcomeOf i v = lookup i [(resultRule r, resultOutcome r) | r <- validationRules v]

adviceOf :: Text -> Validation -> Maybe AdviceResult
adviceOf i v = lookup i [(adviceRule a, a) | a <- validationAdvice v]

reasonOf :: Outcome -> Maybe Reason
reasonOf = \case
  Undetermined r -> Just r
  _ -> Nothing

-- | A Type 1 font program that the text of the page does not use.
withType1 :: Pdf -> Pdf
withType1 p =
  let n = length (pdfBodies p)
   in pageWith "" ("/Font << /F1 " <> num (n + 1) <> " 0 R >>")
        $ addObject "<< /Type /FontDescriptor /FontName /AAAAAA+Std /Flags 32 /FontBBox [0 0 1000 1000] /ItalicAngle 0 /Ascent 800 /Descent -200 /CapHeight 700 /StemV 80 /FontFile 9 0 R >>"
        $ addObject (streamOf "/Length1 6 /Length2 0 /Length3 0" "%!PS-1")
        $ addObject ("<< /Type /Font /Subtype /Type1 /BaseFont /AAAAAA+Std /FontDescriptor " <> num (n + 3) <> " 0 R >>") p

-- | A JPX image XObject in the resources of the page, whose dictionary has these entries.
withJpx :: ByteString -> Pdf -> Pdf
withJpx entries p =
  let n = length (pdfBodies p)
   in pageWith entries ("/XObject << /Im1 " <> num (n + 1) <> " 0 R >>") (addObject (streamOf "/Type /XObject /Subtype /Image /Width 1 /Height 1 /Filter /JPXDecode" "\0\0\0\x0cjP  \r\n\x87\n") p)

streamOf :: ByteString -> ByteString -> ByteString
streamOf dict bytes = "<< " <> dict <> " /Length " <> num (BS.length bytes) <> " >>\nstream\n" <> bytes <> "\nendstream"

num :: Int -> ByteString
num = BC.pack . show

check :: Ledger -> Pdf -> Validation
check l = validate l none . render

{- | The PDF with an update whose cross-reference table names a
cross-reference stream (XRefStm) of n free entries from object 100: the
entries of all the revisions are those of the PDF and n.
-}
withXrefRows :: Int -> ByteString -> ByteString
withXrefRows n pdf =
  let prev = BC.takeWhile (/= '\n') (BS.drop 10 (snd (BS.breakSubstring "startxref\n" pdf)))
      rows = BL.toStrict (Z.compress (BL.fromStrict (BS.replicate (7 * n) 0)))
      stmAt = BS.length pdf
      xrefStm = "99 0 obj\n" <> streamOf ("/Type /XRef /Size 100 /W [1 4 2] /Index [100 " <> num n <> "] /Filter /FlateDecode") rows <> "\nendobj\n"
      tableAt = stmAt + BS.length xrefStm
      table = "xref\n0 0\ntrailer\n<< /Size 100 /XRefStm " <> num stmAt <> " /Prev " <> prev <> " >>\nstartxref\n" <> num tableAt <> "\n%%EOF\n"
   in pdf <> xrefStm <> table

x4ValidateTests :: TestTree
x4ValidateTests =
  testGroup
    "golem-pdf ADR 0017: the PDF/X-4 file-conformance checker"
    [ testCase "golem-pdf ADR 0017: the minimal PDF/X-4 of the tests has no preflight finding" $
        map x4Rule (verifyPdf (render minimalPdf)) @?= [],
      testCase "golem-pdf ADR 0017 I2, I9: with the complete rules, the minimal PDF/X-4 conforms to the file requirements and lists the requirements outside the file" $
        withLedger $ \full -> do
          let v = check (only completeRows full) minimalPdf
          [(resultRule r, resultOutcome r) | r <- validationRules v, resultOutcome r `notElem` [Conforms, NotApplicable]] @?= []
          validationConclusion v @?= ConformsToFileRequirements
          assertBool "requirements outside the file" (not (null (validationExternal v))),
      testCase "golem-pdf ADR 0017 I2: with the whole ledger, the minimal PDF/X-4 is undecided, not conforming, while rules are not implemented" $
        withLedger $ \full -> do
          let v = check full minimalPdf
          validationConclusion v @?= Undecided
          assertBool "an undecided rule" (any (\r -> reasonOf (resultOutcome r) == Just Unreadable) (validationRules v)),
      testCase "golem-pdf ADR 0017 I1, I7: no violation and a Type 1 font program: undecided, the reason is that it needs running" $
        withLedger $ \full -> do
          let type1 = [ruleId r | r <- ledgerRules full, ruleTable r == "type1-postscript-predicates"]
              v = check (only (completeRows <> type1) full) (withType1 minimalPdf)
          [o | r <- validationRules v, resultRule r `notElem` type1, let { o = resultOutcome r }, o `notElem` [Conforms, NotApplicable]] @?= []
          nub [resultOutcome r | r <- validationRules v, resultRule r `elem` type1] @?= [Undetermined NeedsExecution]
          validationConclusion v @?= Undecided,
      testCase "golem-pdf ADR 0017 I3, I7: one violation and a JPX image with a key-locked box: nonconforming, and the box rule stays undecided" $
        withLedger $ \full -> do
          let keyed = [ruleId r | r <- ledgerRules full, ruleState r == Undecidable NeedsKey]
              v = check (only (completeRows <> keyed) full) (withJpx "/PresSteps << >>" minimalPdf)
          assertBool "a rule needs a key" (not (null keyed))
          [resultRule r | r <- validationRules v, resultOutcome r == Violates] @?= ["X4-PRESENT-02"]
          nub [resultOutcome r | r <- validationRules v, resultRule r `elem` keyed] @?= [Undetermined NeedsKey]
          validationConclusion v @?= Nonconforming,
      testCase "golem-pdf ADR 0017 I3: every undecided rule stays in the result of a nonconforming file" $
        withLedger $ \full -> do
          let v = check full (pageWith "/PresSteps << >>" "" minimalPdf)
          validationConclusion v @?= Nonconforming
          length (validationRules v) @?= length [r | r <- ledgerRules full, ruleKind r == FileRule, isJudged (ruleState r)]
          assertBool "undecided rules remain" (any (\r -> reasonOf (resultOutcome r) /= Nothing) (validationRules v)),
      testCase "golem-pdf ADR 0017 I4: a colour space direct or indirect, a content stream compressed or not, give the same states of the rules that are not lexical" $
        withLedger $ \full -> do
          let fn = length (pdfBodies minimalPdf) + 1
              sep = "[/Separation /Gold /DeviceCMYK " <> num fn <> " 0 R]"
              withFn = addObject "<< /FunctionType 2 /Domain [0 1] /C0 [0 0 0 0] /C1 [0 0.2 0.8 0.1] /N 1 >>" minimalPdf
              content = "/CS0 cs 1 scn 0 0 10 10 re f"
              direct' = setObject 7 (streamOf "" content) (pageWith "" ("/ColorSpace << /CS0 " <> sep <> " >>") withFn)
              indirect' = setObject 7 (streamOf "" content) (pageWith "" ("/ColorSpace << /CS0 " <> num (fn + 1) <> " 0 R >>") (addObject sep withFn))
              hexed = setObject 7 (streamOf "/Filter /ASCIIHexDecode" (hexOf content <> ">")) (pageWith "" ("/ColorSpace << /CS0 " <> sep <> " >>") withFn)
              lexical = [ruleId r | r <- ledgerRules full, ruleLexical r]
              states v = [(resultRule r, resultOutcome r) | r <- validationRules v, resultRule r `notElem` lexical]
          states (check full indirect') @?= states (check full direct')
          states (check full hexed) @?= states (check full direct'),
      testCase "golem-pdf ADR 0017 I5: the same PDF, ledger and lists give the same result twice" $
        withLedger $ \full -> do
          let callers = Callers ["Corporate Blue"] ["Rouge"]
              pdf = render (separationPdf ["Corporate Blue", "シアン", "DIC 156"])
          validate full callers pdf @?= validate full callers pdf,
      testCase "golem-pdf ADR 0017 I6: a PDF whose broken cross-reference a repair could read does not conform" $
        withLedger $ \full -> do
          let good = render minimalPdf
              before = fst (BS.breakSubstring "startxref\n" good)
              broken = before <> "startxref\n" <> num 12 <> "\n%%EOF\n"
              v = validate full none broken
          outcomeOf "X4-READ-01" v @?= Just Violates
          assertBool "not conforming" (validationConclusion v /= ConformsToFileRequirements)
          validationConclusion v @?= Nonconforming,
      testCase "golem-pdf ADR 0017 I7: nesting at the limit is read; one more is undecided over the limits, and the limit is in the result" $
        withLedger $ \full -> do
          -- the page dictionary and 255 arrays are 256 levels
          let at = check (only completeRows full) (pageWith ("/Golem " <> nested 255) "" minimalPdf)
              over = check (only completeRows full) (pageWith ("/Golem " <> nested 256) "" minimalPdf)
          outcomeOf "X4-READ-01" at @?= Just Conforms
          outcomeOf "X4-READ-01" over @?= Just (Undetermined OverLimit)
          limitNesting (validationLimits over) @?= 256
          validationConclusion over @?= Undecided,
      testCase "golem-pdf ADR 0017 I6, I7: cross-reference entries at the limit are read; one more is undecided over the limits, not a violation of X4-READ-01" $
        withLedger $ \full -> do
          let base = render minimalPdf
              listed = length (pdfBodies minimalPdf) + 1
              at = validate (only completeRows full) none (withXrefRows (8388607 - listed) base)
              over = validate (only completeRows full) none (withXrefRows (8388608 - listed) base)
          outcomeOf "X4-READ-01" at @?= Just Conforms
          outcomeOf "X4-READ-01" over @?= Just (Undetermined OverLimit)
          limitXrefEntries (validationLimits over) @?= 8388607
          validationConclusion over @?= Undecided,
      testCase "golem-pdf ADR 0017 I7: a stream that the standard allows and the checker cannot decode is undecided, unreadable" $
        withLedger $ \full -> do
          let v = check full (setObject 7 (streamOf "/Filter /RunLengthDecode" "\x0c0 0 m 10 10 l S\x80") minimalPdf)
          outcomeOf "X4-OPERATOR-01" v @?= Just (Undetermined Unreadable),
      testCase "golem-pdf ADR 0017 I7: every undecided rule has one of the four reasons" $
        withLedger $ \full ->
          forM_ [minimalPdf, withType1 minimalPdf, withJpx "" minimalPdf] $ \p ->
            forM_ (validationRules (check full p)) $ \r -> case resultOutcome r of
              Undetermined reason -> assertBool (show r) (reason `elem` [minBound .. maxBound])
              _ -> pure (),
      testCase "golem-pdf ADR 0017 I8, I12: ｼｱﾝ and cyan do not follow the process-colour recommendation, シアン 2 is not reported; the conclusion does not change" $
        withLedger $ \full -> do
          let pdf = render (separationPdf ["ｼｱﾝ", "cyan", "シアン 2"])
              v = validate full none pdf
              plain = validate full (Callers ["ｼｱﾝ", "cyan", "シアン 2"] []) pdf
          fmap adviceOutcome (adviceOf "X4-REC-10" v) @?= Just DoesNotFollow
          fmap adviceFindings (adviceOf "X4-REC-10" v) @?= Just (sort ["ｼｱﾝ", "cyan"])
          validationConclusion v @?= validationConclusion plain
          [(resultRule r, resultOutcome r) | r <- validationRules v] @?= [(resultRule r, resultOutcome r) | r <- validationRules plain],
      testCase "golem-pdf ADR 0017 I8: DIC 156 follows the spot-name recommendation and Corporate Blue does not; the conclusion does not change" $
        withLedger $ \full -> do
          let v = check full (separationPdf ["DIC 156", "Corporate Blue"])
          fmap adviceFindings (adviceOf "X4-REC-09" v) @?= Just ["Corporate Blue"]
          validationConclusion v @?= validationConclusion (validate full (Callers ["Corporate Blue"] []) (render (separationPdf ["DIC 156", "Corporate Blue"])))
          fmap adviceOutcome (adviceOf "X4-REC-09" (check full (separationPdf ["DIC 156", "PANTONE 185 C", "hks 43 k"]))) @?= Just Follows
          fmap adviceOutcome (adviceOf "X4-REC-09" (validate full (Callers ["Corporate Blue"] []) (render (separationPdf ["CORPORATE BLUE"])))) @?= Just Follows
          fmap adviceOutcome (adviceOf "X4-REC-10" (validate full (Callers [] ["Rouge"]) (render (separationPdf ["rouge"])))) @?= Just DoesNotFollow,
      testCase "golem-pdf ADR 0017 I9: the result lists the requirements outside the file and the SHA-256 of every table, whatever the conclusion" $
        withLedger $ \full ->
          forM_ [minimalPdf, pageWith "/PresSteps << >>" "" minimalPdf] $ \p -> do
            let v = check full p
            map fst (validationExternal v) @?= [ruleId r | r <- ledgerRules full, ruleKind r == ExternalRequirement]
            map fst (validationLedgerHashes v) @?= map fst (ledgerHashes full)
            assertBool "hashes" (all ((== 64) . T.length . snd) (validationLedgerHashes v)),
      testCase "golem-pdf ADR 0017 I10: the rule of a result has its ledger identifier and, when implemented, the preflight rule name" $
        withLedger $ \full -> do
          let v = check full (setObject 4 "<< /Type /OutputIntent /S /GTS_PDFX /OutputConditionIdentifier (Custom) /DestOutputProfile 6 0 R >>" minimalPdf)
              r = [x | x <- validationRules v, resultRule x == "X4-INTENT-14"]
          map resultOutcome r @?= [Violates]
          map resultImplementations r @?= [["output-condition-info"]]
          forM_ (validationRules v) $ \x -> assertBool (show x) (not (T.null (resultRule x))),
      testCase "golem-pdf ADR 0017 I11: a preflight violation is a violation of the checker, a preflight uninspected rule is undecided with its reason" $
        withLedger $ \full ->
          forM_ [pageWith "/PresSteps << >>" "" minimalPdf, setObject 7 (streamOf "/Filter /RunLengthDecode" "\x80") minimalPdf, setObject 4 "<< /Type /OutputIntent /S /GTS_PDFX /OutputConditionIdentifier (Custom) /DestOutputProfile 6 0 R >>" minimalPdf] $ \p -> do
            let findings = verifyPdf (render p)
                v = check full p
            assertBool "findings" (not (null findings))
            forM_ (Map.toList (Map.fromListWith (<>) [(x4Ledger f, [f]) | f <- findings])) $ \(row, fs) ->
              outcomeOf row v
                @?= Just
                  ( if any (not . x4Unchecked) fs
                      then Violates
                      else Undetermined (minimum (mapMaybe x4Reason fs))
                  ),
      testCase "golem-pdf ADR 0017 I10: each preflight rule maps to a row of the ledger whose implementation names it" $
        withLedger $ \full -> do
          let rows = Map.fromList [(ruleId r, r) | r <- ledgerRules full]
              pdfs = [minimalPdf, pageWith "/PresSteps << >>" "" minimalPdf, setObject 7 (streamOf "/Filter /RunLengthDecode" "\x80") minimalPdf, withType1 minimalPdf, withJpx "" minimalPdf, trailerWith "/Encrypt << >>" minimalPdf]
          forM_ (concatMap (verifyPdf . render) pdfs) $ \f -> case Map.lookup (x4Ledger f) rows of
            Nothing -> assertFailure ("no ledger row for " <> show f)
            Just r -> do
              assertBool (show f) (x4Rule f `elem` ruleImplementations r)
              assertBool (show f) (ruleKind r == FileRule && isJudged (ruleState r)),
      testCase "golem-pdf ADR 0017: a ledger whose limits are not those of the checker is refused" $ do
        files <- mapM (\n -> (n,) <$> BS.readFile (ledgerDir <> "/" <> n)) ["limits.tsv", "spot-name-patterns.tsv", "process-color-words.tsv", "decisions.tsv", "icc-registry-names.tsv"]
        let changed = [(n, if n == "limits.tsv" then BC.pack (map (\c -> if c == '6' then '7' else c) (BC.unpack b)) else b) | (n, b) <- files]
        either (const (pure ())) (const (assertFailure "accepted")) (parseLedger changed)
        unless (either (const False) (const True) (parseLedger files)) (assertFailure "the tables alone are refused"),
      registryTests
    ]

-- | The output intent of 'minimalPdf' with this identifier and these more entries.
intentWith :: Maybe ByteString -> ByteString -> Pdf
intentWith identifier entries =
  setObject 4 ("<< /Type /OutputIntent /S /GTS_PDFX " <> maybe "" ("/OutputConditionIdentifier " <>) identifier <> " " <> entries <> " /DestOutputProfile 6 0 R >>") minimalPdf

colorOrg :: ByteString
colorOrg = "/RegistryName (http://www.color.org)"

registryRow :: Text
registryRow = "X4-IDX-6.4.2.1-11"

-- | The words of the reason of an undecided rule.
reasonWord :: Maybe Outcome -> Maybe Text
reasonWord = \case
  Just (Undetermined r) -> Just (reasonText r)
  _ -> Nothing

-- | The names of icc-registry-names.tsv: the first column of the rows after the header.
tableNames :: ByteString -> [Text]
tableNames bytes = [T.takeWhile (/= '\t') l | l <- drop 1 (T.lines (T.pack (BC.unpack bytes))), not (T.null l)]

registryTests :: TestTree
registryTests =
  testGroup
    "golem-pdf ADR 0021: the registered output conditions against the hand-written list"
    [ testCase "golem-pdf ADR 0021 I1: http://www.color.org and JC200103 conform, and the preflight has no output-condition-registry finding" $
        withLedger $ \full -> do
          let p = intentWith (Just "(JC200103)") colorOrg
          outcomeOf registryRow (check full p) @?= Just Conforms
          [f | f <- verifyPdf (render p), x4Rule f == "output-condition-registry"] @?= [],
      testCase "golem-pdf ADR 0021 I1, I5: JC200103 written as a UTF-16BE text string conforms" $
        withLedger $ \full -> do
          let p = intentWith (Just "<FEFF004A0043003200300030003100300033>") colorOrg
          outcomeOf registryRow (check full p) @?= Just Conforms
          [f | f <- verifyPdf (render p), x4Rule f == "output-condition-registry"] @?= [],
      testCase "golem-pdf ADR 0021 I2: Japan Web Coated (Ad) is undecided, not in the registry list" $
        withLedger $ \full ->
          reasonWord (outcomeOf registryRow (check full (intentWith (Just "(Japan Web Coated \\(Ad\\))") colorOrg))) @?= Just "登録簿の一覧に無い",
      testCase "golem-pdf ADR 0021 I2, I5: jc200103 and JC200103 with a trailing space are undecided, not in the registry list" $
        withLedger $ \full ->
          forM_ ["(jc200103)", "(JC200103 )"] $ \ident ->
            reasonWord (outcomeOf registryRow (check full (intentWith (Just ident) colorOrg))) @?= Just "登録簿の一覧に無い",
      testCase "golem-pdf ADR 0021 I2: the preflight finding of a name not in the list gives the reason in the preflight too" $
        forM_ [f | f <- verifyPdf (render (intentWith (Just "(Japan Web Coated \\(Ad\\))") colorOrg)), x4Rule f == "output-condition-registry"] $ \f -> do
          x4Ledger f @?= registryRow
          fmap reasonText (x4Reason f) @?= Just "登録簿の一覧に無い",
      testCase "golem-pdf ADR 0021 I3: http://www.color.org without an identifier: row 11 does not apply and the identifier rule is violated" $
        withLedger $ \full -> do
          let v = check full (intentWith Nothing colorOrg)
          outcomeOf registryRow v @?= Just NotApplicable
          outcomeOf "X4-INTENT-02" v @?= Just Violates,
      testCase "golem-pdf ADR 0021 I3: no RegistryName, Japan Web Coated (Ad) and Info: row 11 does not apply" $
        withLedger $ \full ->
          outcomeOf registryRow (check full (intentWith (Just "(Japan Web Coated \\(Ad\\))") "/Info (Japan Web Coated (Ad))")) @?= Just NotApplicable,
      testCase "golem-pdf ADR 0021 I6: RegistryName http://example.com violates X4-INTENT-05 and row 11 does not apply" $
        withLedger $ \full -> do
          let v = check full (intentWith (Just "(JC200103)") "/RegistryName (http://example.com)")
          outcomeOf "X4-INTENT-05" v @?= Just Violates
          outcomeOf registryRow v @?= Just NotApplicable,
      testCase "golem-pdf ADR 0021 I4: every condition the writer takes as registered is in the list of the checker" $
        forM_ registeredConditions $ \(condition, _) ->
          assertBool (T.unpack condition) (condition `elem` checkerRegistryNames),
      testCase "golem-pdf ADR 0021 I7: the names of icc-registry-names.tsv are the list of the checker" $ do
        bytes <- BS.readFile (ledgerDir <> "/icc-registry-names.tsv")
        sort (tableNames bytes) @?= sort checkerRegistryNames,
      testCase "golem-pdf ADR 0021 I7: a ledger whose registry names are not those of the checker is refused" $ do
        files <- mapM (\n -> (n,) <$> BS.readFile (ledgerDir <> "/" <> n)) ["limits.tsv", "spot-name-patterns.tsv", "process-color-words.tsv", "decisions.tsv", "icc-registry-names.tsv"]
        let added = [(n, if n == "icc-registry-names.tsv" then b <> "Japan Web Coated (Ad)\t未確認\n" else b) | (n, b) <- files]
            removed = [(n, if n == "icc-registry-names.tsv" then BC.unlines (filter (not . BC.isPrefixOf "FOGRA39") (BC.lines b)) else b) | (n, b) <- files]
        either (const (pure ())) (const (assertFailure "an extra name is accepted")) (parseLedger added)
        either (const (pure ())) (const (assertFailure "a missing name is accepted")) (parseLedger removed)
    ]

isJudged :: RuleState -> Bool
isJudged = \case
  Decided -> True
  Undecidable _ -> True
  _ -> False

hexOf :: ByteString -> ByteString
hexOf = BS.concatMap (\w -> BC.pack [digit (w `div` 16), digit (w `mod` 16)])
  where
    digit d = "0123456789abcdef" !! fromIntegral d
