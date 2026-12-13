{- | The PDF/X-4 file-conformance checker (golem-pdf ADR 0017): judge the
bytes of a finished PDF against the rule ledger, rule by rule, and draw one
of three conclusions.

Each file rule of the ledger ends in one of four states. A rule is violated
when the shared preflight implementation (Golem.Pdf.X4) finds a violation
of its row; it is undecided, with the reason, when the preflight could not
inspect it. A rule without a finding conforms when its implementation is
complete and it applies, and is not applicable when it does not apply.
The rules of a table that only applies to a kind of content (an image
codec, a kind of font program, annotations, transparency, PDF/X-4p) are
not applicable when the file has no such content. Any other rule without
a finding is undecided: the reason its row gives, or 'Unreadable' when the
checker has no complete implementation of it.

Recommendations are reported apart and never change the conclusion; the
requirements outside the file are listed whatever the conclusion is.
-}
module Golem.Pdf.X4.Validate
  ( Outcome (..),
    Advice (..),
    Conclusion (..),
    RuleResult (..),
    AdviceResult (..),
    Callers (..),
    Validation (..),
    validate,
    preflightWithLedger,
    conclude,
  )
where

import Data.ByteString qualified as BS
import Data.Char (isDigit, isSpace)
import Data.Either (fromRight)
import Data.IntMap.Strict qualified as IntMap
import Data.List (nub, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.Normalize (NormalizationMode (NFKC), normalize)
import Golem.Pdf.Import (ImportError (..), externalFileStream, importErrorOverLimit, readInspectionObjects)
import Golem.Pdf.Object
import Golem.Pdf.X4 (verifyObjects, verifyPdf)
import Golem.Pdf.X4.Check (Location (..), Objects, X4Problem, field, name, objectNumber, order, pdfText, rawName, reasonText, string, unchecked, x4Detail, x4Ledger, x4Object, x4Page, x4Reason, x4Rule)
import Golem.Pdf.X4.Color (decodeObjectStream, iccRegistry)
import Golem.Pdf.X4.Ledger

-- | The state of a file rule (golem-pdf ADR 0017).
data Outcome = Conforms | Violates | NotApplicable | Undetermined !Reason
  deriving stock (Eq, Ord, Show)

-- | The state of a recommendation: it never changes the conclusion.
data Advice = Follows | DoesNotFollow | AdviceNotApplicable | AdviceUndetermined !Reason
  deriving stock (Eq, Ord, Show)

data Conclusion
  = -- | a rule is violated
    Nonconforming
  | -- | no rule is violated and a rule is undecided
    Undecided
  | -- | every rule conforms or does not apply; the requirements outside the file are not checked
    ConformsToFileRequirements
  deriving stock (Eq, Ord, Show)

data RuleResult = RuleResult
  { resultRule :: !Text,
    resultImplementations :: ![Text],
    resultOutcome :: !Outcome,
    -- | what the implementation found, with the object and the page
    resultFindings :: ![Text]
  }
  deriving stock (Eq, Show)

data AdviceResult = AdviceResult
  { adviceRule :: !Text,
    adviceImplementations :: ![Text],
    adviceOutcome :: !Advice,
    -- | the names or values that do not follow it
    adviceFindings :: ![Text]
  }
  deriving stock (Eq, Show)

-- | What the caller adds: spot-colour names it accepts, and words a spot-colour name must not be.
data Callers = Callers
  { callerSpotNames :: ![Text],
    callerProcessWords :: ![Text]
  }
  deriving stock (Eq, Show)

data Validation = Validation
  { validationConclusion :: !Conclusion,
    validationRules :: ![RuleResult],
    validationAdvice :: ![AdviceResult],
    -- | the requirements outside the file: identifier and what they ask
    validationExternal :: ![(Text, Text)],
    validationLedgerHashes :: ![(FilePath, Text)],
    validationLimits :: !Limits
  }
  deriving stock (Eq, Show)

-- | The conclusion from the states of the file rules (I1, I2, I3).
conclude :: [Outcome] -> Conclusion
conclude outcomes
  | Violates `elem` outcomes = Nonconforming
  | any undetermined outcomes = Undecided
  | otherwise = ConformsToFileRequirements
  where
    undetermined = \case
      Undetermined _ -> True
      _ -> False

-- | Judge a PDF against the ledger (golem-pdf ADR 0017).
validate :: Ledger -> Callers -> BS.ByteString -> Validation
validate ledger callers bytes =
  Validation
    { validationConclusion = conclude (map resultOutcome rules),
      validationRules = rules,
      validationAdvice = advice,
      validationExternal = [(ruleId r, ruleApplies r) | r <- ledgerRules ledger, ruleKind r == ExternalRequirement],
      validationLedgerHashes = ledgerHashes ledger,
      validationLimits = ledgerLimits ledger
    }
  where
    judged = [r | r <- ledgerRules ledger, judgedState (ruleState r)]
    judgedState = \case
      Decided -> True
      Undecidable _ -> True
      _ -> False
    fileRules = [r | r <- judged, ruleKind r == FileRule]
    recommendations = [r | r <- judged, ruleKind r == Recommendation]
    (rules, advice) = case readInspectionObjects bytes of
      Left err ->
        let reason
              | importErrorOverLimit err = OverLimit
              | otherwise = Unreadable
            external = err == Malformed externalFileStream
            structure = case err of
              Malformed _ | not (importErrorOverLimit err), not external -> Violates
              _ -> Undetermined reason
            outcome r
              | external && ruleId r == externalStreamRule = Violates
              | ruleId r == readRule = structure
              | otherwise = Undetermined reason
         in ( [RuleResult (ruleId r) (ruleImplementations r) (outcome r) [] | r <- fileRules],
              [AdviceResult (ruleId r) (ruleImplementations r) (AdviceUndetermined reason) [] | r <- recommendations]
            )
      Right (objects, trailer) ->
        let found = Map.fromListWith (flip (<>)) [(x4Ledger p, [p]) | p <- verifyObjects objects trailer]
            inv = inventory objects trailer
         in (map (judgeRule inv found) fileRules, map (judgeAdvice inv callers ledger) recommendations)

{- | Add uninspected conditions from the frozen ledger to the shared
preflight findings. Do not duplicate a finding or replace a more
specific inspection failure with a pending decision.
-}
preflightWithLedger :: Ledger -> BS.ByteString -> [X4Problem]
preflightWithLedger ledger bytes = case readInspectionObjects bytes of
  Left _ -> verifyPdf bytes
  Right (objects, trailer) ->
    let issues = verifyObjects objects trailer
        found = Map.fromListWith (flip (<>)) [(x4Ledger p, [p]) | p <- issues]
        inv = inventory objects trailer
        pending =
          [ unchecked "" "pending-evidence" (ruleId r) (Location Nothing Nothing) (reasonText PendingEvidence)
          | r <- ledgerRules ledger,
            ruleKind r == FileRule,
            ruleState r == Undecidable PendingEvidence,
            Map.notMember (ruleId r) found,
            resultOutcome (judgeRule inv found r) == Undetermined PendingEvidence
          ]
     in order (issues <> pending)

-- | The row of reading the file itself (golem-pdf ADR 0017 I6).
readRule :: Text
readRule = "X4-READ-01"

{- | The row of streams in external files (6.7): the reader stops at such
a stream, so the rule is violated and the rest of the file is not read.
-}
externalStreamRule :: Text
externalStreamRule = "X4-FILES-04"

judgeRule :: Inventory -> Map.Map Text [X4Problem] -> LedgerRule -> RuleResult
judgeRule inv found r =
  RuleResult (ruleId r) (ruleImplementations r) outcome (sort (map describe problems))
  where
    problems = Map.findWithDefault [] (ruleId r) found
    violations = [p | p <- problems, isNothing (x4Reason p)]
    reasons = sort (mapMaybe x4Reason problems)
    family = tableApplies inv (ruleTable r)
    outcome
      | not (null violations) = Violates
      | (reason : _) <- reasons = Undetermined reason
      | ruleId r == "XMP-013", Map.member "X4-XMP-06" found = Undetermined Unreadable
      | ruleId r == "XMP-013" = NotApplicable
      | Undecidable PendingEvidence <- ruleState r,
        family /= Just False,
        maybe True ($ inv) (lookup (ruleId r) complete) =
          Undetermined PendingEvidence
      | "permission" `elem` ruleImplementations r = if family == Just False then NotApplicable else Conforms
      | Just applies <- lookup (ruleId r) complete = if applies inv then Conforms else NotApplicable
      | family == Just False = NotApplicable
      | Undecidable reason <- ruleState r = Undetermined reason
      | otherwise = Undetermined Unreadable

describe :: X4Problem -> Text
describe p =
  T.concat
    [ x4Rule p,
      ": ",
      x4Detail p,
      maybe "" (\n -> "（オブジェクト " <> T.pack (show n) <> "）") (x4Object p),
      maybe "" (\n -> "（ページ " <> T.pack (show n) <> "）") (x4Page p)
    ]

{- | The rows whose preflight implementation covers the whole rule, with
when they apply: only these may conform without a finding.
-}
complete :: [(Text, Inventory -> Bool)]
complete =
  [ ("X4-READ-01", const True),
    ("X4-ENCRYPT-01", const True),
    ("X4-FILES-01", \i -> invForms i || invImages i),
    ("X4-FILES-02", invForms),
    ("X4-FILES-04", invStreams),
    ("X4-POSTSCRIPT-01", invXObjects),
    ("X4-POSTSCRIPT-02", invForms),
    ("X4-PRESENT-01", invNames),
    ("X4-PRESENT-02", const True),
    ("X4-XFA-01", invAcroForm),
    ("X4-DECL-03", invInfo),
    ("X4-PAGE-01", const True),
    ("X4-PAGE-02", const True),
    ("X4-PAGE-03", invBleedBox),
    ("X4-PAGE-04", invCropBox),
    ("X4-PAGE-05", const True),
    ("X4-XMP-01", const True),
    ("X4-DECL-01", const True),
    ("X4-TRAPPED-01", const True),
    ("X4-XMP-14", const True),
    ("X4-INTENT-07", invOutputIntents),
    ("X4-IDX-6.4.2.1-11", invRegisteredIntent)
  ]

-- | Whether the rules of a ledger table can apply: Nothing when the file alone may hold their subject anywhere.
tableApplies :: Inventory -> Text -> Maybe Bool
tableApplies inv t
  | t `elem` ["codec-fax-codewords", "codec-fax-predicates"] = filt ["CCITTFaxDecode"]
  | t `elem` ["codec-jpeg-qm-transitions", "codec-t81-state-predicates"] = filt ["DCTDecode"]
  | t == "codec-t81-t88-fields" = filt ["DCTDecode", "JBIG2Decode"]
  | t `elem` ["codec-decode-boundaries", "codec-decode-rules", "codec-state-predicates"] = filt ["DCTDecode", "JPXDecode", "JBIG2Decode", "CCITTFaxDecode"]
  | t `elem` ["codec-jpx-boxes", "codec-t801-box-fields", "codec-jp2-reconstruction-predicates", "jpx-bim-predicates", "jpx-ipr-predicates", "jpx-signature-predicates"] = filt ["JPXDecode"]
  | t == "codec-mq-transitions" = filt ["JPXDecode", "JBIG2Decode"]
  | t `elem` ["cmap-cross-byte-ranges", "cmap-mapping-predicates", "predefined-cmap-names"] = Just (Set.member "Type0" (invFontTypes inv))
  | "type1-" `T.isPrefixOf` t = Just (any (`Set.member` invFontFiles inv) ["FontFile", "FontFile3/Type1C"])
  | t == "type2-charstring-rules" = Just (any (`Set.member` invFontFiles inv) ["FontFile3/Type1C", "FontFile3/CIDFontType0C", "FontFile3/OpenType"])
  | t == "sfnt-font-predicates" = Just (any (`Set.member` invFontFiles inv) ["FontFile2", "FontFile3/OpenType"])
  | t `elem` ["embedded-font-format-rules", "font-rules"] = Just (not (Set.null (invFontTypes inv)))
  | t == "pdf16-annotation-predicates" = Just (invAnnotations inv)
  | t == "pdf16-function-shading-predicates" = Just (invShading inv)
  | t == "pdf16-transparency-predicates" = Just (invTransparency inv)
  | t == "annex-a-rules" = Just (invProfileRef inv)
  | otherwise = Nothing
  where
    filt names = if invInlineUnknown inv then Nothing else Just (any (`Set.member` invFilters inv) names)

-- | What the file holds, for when rules apply (golem-pdf ADR 0017).
data Inventory = Inventory
  { invFilters :: !(Set Text),
    -- | a content stream could not be decoded, so its inline images are unknown
    invInlineUnknown :: !Bool,
    invFontTypes :: !(Set Text),
    -- | FontFile, FontFile2, FontFile3/<Subtype>
    invFontFiles :: !(Set Text),
    invAnnotations :: !Bool,
    invShading :: !Bool,
    invTransparency :: !Bool,
    invProfileRef :: !Bool,
    invForms :: !Bool,
    invImages :: !Bool,
    invXObjects :: !Bool,
    invStreams :: !Bool,
    invNames :: !Bool,
    invAcroForm :: !Bool,
    invInfo :: !Bool,
    invBleedBox :: !Bool,
    invCropBox :: !Bool,
    invOutputIntents :: !Bool,
    -- | the one GTS_PDFX output intent has the ICC RegistryName and a text-string identifier (golem-pdf ADR 0021)
    invRegisteredIntent :: !Bool,
    -- | the names of Separation colour spaces and of the colorants of DeviceN
    invSpotNames :: ![Text]
  }

inventory :: Objects -> Obj -> Inventory
inventory objects trailer =
  Inventory
    { invFilters = Set.fromList (concatMap streamFilters streams <> inlineFilters),
      invInlineUnknown = inlineUnknown,
      invFontTypes = Set.fromList [t | d <- dicts, typed "Font" d, Just t <- [nameOf "Subtype" d]],
      invFontFiles = Set.fromList (concatMap fontFiles dicts),
      invAnnotations = any (\d -> maybe False (not . null) (field "Annots" d >>= arrayOf)) dicts,
      invShading = any (\d -> has "FunctionType" d || has "ShadingType" d) dicts,
      invTransparency = any (\d -> any (`has` d) ["SMask", "BM", "CA", "ca"] || (has "Group" d && transparencyGroup d)) dicts,
      invProfileRef = any (has "DestOutputProfileRef") dicts,
      invForms = any (subtyped "Form") streams,
      invImages = any (subtyped "Image") streams,
      invXObjects = any (\d -> typed "XObject" d || any (`subtyped` d) ["Form", "Image", "PS"]) streams,
      invStreams = not (null streams),
      invNames = maybe False (has "Names") catalog,
      invAcroForm = maybe False (has "AcroForm") catalog,
      invInfo = has "Info" trailer,
      invBleedBox = any (has "BleedBox") dicts,
      invCropBox = any (has "CropBox") dicts,
      invOutputIntents = maybe False (has "OutputIntents") catalog,
      invRegisteredIntent = case [i | i <- intents, nameOf "S" i == Just "GTS_PDFX"] of
        [intent] -> textOf "RegistryName" intent == Just iccRegistry && isJust (textOf "OutputConditionIdentifier" intent)
        _ -> False,
      invSpotNames = nub (concatMap spots everything)
    }
  where
    everything = concatMap walk (IntMap.elems objects <> [trailer])
    walk o =
      o : case o of
        ODict kv -> concatMap (walk . snd) kv
        OStream kv _ -> concatMap (walk . snd) kv
        OArr xs -> concatMap walk xs
        _ -> []
    dicts = [o | o <- everything, isDict o]
    isDict = \case
      ODict _ -> True
      OStream _ _ -> True
      _ -> False
    streams = [o | o@(OStream _ _) <- IntMap.elems objects]
    resolve' o = case o of
      ORef n -> fromMaybe ONull (IntMap.lookup n objects)
      _ -> o
    catalog = field "Root" trailer >>= Just . resolve'
    has k = isJust . field k
    nameOf k d = field k d >>= name . resolve'
    typed t d = nameOf "Type" d == Just t
    subtyped t d = nameOf "Subtype" d == Just t
    arrayOf o = case resolve' o of
      OArr xs -> Just xs
      _ -> Nothing
    intents = maybe [] (map resolve') (catalog >>= field "OutputIntents" >>= arrayOf)
    textOf k d = field k d >>= string . resolve' >>= pdfText
    transparencyGroup d = maybe False (\g -> nameOf "S" g == Just "Transparency") (field "Group" d >>= Just . resolve')
    fontFiles d =
      ["FontFile" | has "FontFile" d]
        <> ["FontFile2" | has "FontFile2" d]
        <> ["FontFile3/" <> fromMaybe "" (nameOf "Subtype" s) | Just s <- [resolve' <$> field "FontFile3" d]]
    streamFilters d = case resolve' <$> field "Filter" d of
      Just (OName n) -> [n]
      Just (OArr xs) -> mapMaybe (name . resolve') xs
      _ -> []
    -- streams that are not images nor fonts may be content streams with inline images
    contentLike d = not (any (`subtyped` d) ["Image", "XML"]) && not (typed "Metadata" d) && not (typed "XRef" d) && not (typed "ObjStm" d)
    decoded = [(n, decodeObjectStream (Right . resolve') (ORef n)) | (n, o@(OStream _ _)) <- IntMap.toList objects, contentLike o, not (fontStream n)]
    fontStreamNumbers = Set.fromList [n | d <- dicts, k <- ["FontFile", "FontFile2", "FontFile3"], Just r <- [field k d], Just n <- [objectNumber r]]
    fontStream n = Set.member n fontStreamNumbers
    inlineUnknown = any (either (const True) (const False) . snd) decoded
    inlineFilters =
      concat
        [ ["DCTDecode" | any (`BS.isInfixOf` b) ["/DCT", "/DCTDecode"]]
            <> ["CCITTFaxDecode" | any (`BS.isInfixOf` b) ["/CCF", "/CCITTFaxDecode"]]
        | (_, Right b) <- decoded
        ]
    spots = \case
      OArr [OName "Separation", OName n, _, _] -> [spotText n | n `notElem` notSpots]
      OArr (OName "DeviceN" : names : _) -> [spotText n | Just xs <- [arrayOf names], OName n <- map resolve' xs, n `notElem` notSpots]
      _ -> []
    notSpots = ["All", "None", "Cyan", "Magenta", "Yellow", "Black"]
    -- the name as UTF-8 after #xx; a name that is not UTF-8 stays as written (PDF16-NAME-01 reports it)
    spotText n = fromRight n (TE.decodeUtf8' (rawName n))

judgeAdvice :: Inventory -> Callers -> Ledger -> LedgerRule -> AdviceResult
judgeAdvice inv callers ledger r = AdviceResult (ruleId r) (ruleImplementations r) outcome (sort offending)
  where
    spotNames = invSpotNames inv
    (outcome, offending)
      | ruleId r == spotPatternRule = spotAdvice (filter (not . industryName) spotNames)
      | ruleId r == processWordRule = spotAdvice (filter processWord spotNames)
      | tableApplies inv (ruleTable r) == Just False = (AdviceNotApplicable, [])
      | Undecidable reason <- ruleState r = (AdviceUndetermined reason, [])
      | otherwise = (AdviceUndetermined Unreadable, [])
    spotAdvice bad
      | null spotNames = (AdviceNotApplicable, [])
      | null bad = (Follows, [])
      | otherwise = (DoesNotFollow, bad)
    fold' = T.toCaseFold . normalize NFKC
    callerNames = Set.fromList (map fold' (callerSpotNames callers))
    words' = Set.fromList (map fold' (ledgerProcessWords ledger <> callerProcessWords callers))
    industryName n = Set.member (fold' n) callerNames || any (matches (fold' n)) (ledgerSpotPatterns ledger)
    processWord n = Set.member (fold' n) words'
    matches n p = fromMaybe False $ do
      rest <- T.stripPrefix (fold' (spotPrefix p)) n
      let afterSeparator = T.dropWhile (\c -> isSpace c || c == '-') rest
          (digits, afterNumber) = T.span isDigit afterSeparator
          suffix = T.strip afterNumber
      pure (not (T.null digits) && suffix `elem` map fold' (spotSuffixes p))

-- | The recommendations of 6.4.3.4 on spot-colour names (golem-pdf ADR 0017).
spotPatternRule, processWordRule :: Text
spotPatternRule = "X4-REC-09"
processWordRule = "X4-REC-10"
