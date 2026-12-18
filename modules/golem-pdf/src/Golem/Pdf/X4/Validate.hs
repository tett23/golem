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
    FindingDetail (..),
    RuleResult (..),
    AdviceResult (..),
    Callers (..),
    emptyCallers,
    Validation (..),
    ExternalProfile (..),
    readExternalProfile,
    validate,
    preflightWithLedger,
    conclude,
  )
where

import Data.ByteString qualified as BS
import Data.Char (isDigit, isSpace)
import Data.Either (fromRight, rights)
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
import Golem.Pdf.X4.Check (Location (..), Objects, X4Problem, field, name, objectNumber, order, pdfText, rawName, reasonText, resolve, string, unchecked, x4Detail, x4Ledger, x4Object, x4Page, x4Reason, x4Rule)
import Golem.Pdf.X4.Color (ExternalProfile (..), decodeObjectStream, iccRegistry, readExternalProfile)
import Golem.Pdf.X4.Ledger
import Golem.Pdf.X4.Xml qualified as XML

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

data FindingDetail = FindingDetail
  { findingDetailMessage :: !Text,
    findingDetailObject :: !(Maybe Int),
    findingDetailPage :: !(Maybe Int)
  }
  deriving stock (Eq, Show)

data RuleResult = RuleResult
  { resultRule :: !Text,
    resultImplementations :: ![Text],
    resultOutcome :: !Outcome,
    -- | what the implementation found, with the object and the page
    resultFindings :: ![Text],
    resultDetails :: ![FindingDetail]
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

-- | What the caller adds: spot-colour names it accepts, words a spot-colour name must not be, and external ICC profiles for PDF/X-4p.
data Callers = Callers
  { callerSpotNames :: ![Text],
    callerProcessWords :: ![Text],
    callerExternalProfiles :: ![BS.ByteString]
  }
  deriving stock (Eq, Show)

emptyCallers :: Callers
emptyCallers = Callers [] [] []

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
            in ( [RuleResult (ruleId r) (ruleImplementations r) (outcome r) [] [] | r <- fileRules],
                 [AdviceResult (ruleId r) (ruleImplementations r) (AdviceUndetermined reason) [] | r <- recommendations]
               )
      Right (objects, trailer) ->
        let inv = inventory objects trailer
            annexA = verifyAnnexA objects trailer (invPdfxVersion inv) (callerExternalProfiles callers)
            rawProblems = verifyObjects objects trailer
            problems
              | invIsPdfX4p inv = filter (\p -> x4Rule p `notElem` ["xmp-version", "output-profile-missing", "output-profile-reference"]) rawProblems
              | otherwise = rawProblems
            found = Map.fromListWith (flip (<>)) [(x4Ledger p, [p]) | p <- problems]
         in (map (judgeRule inv annexA found) fileRules, map (judgeAdvice inv callers ledger) recommendations)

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
            resultOutcome (judgeRule inv Map.empty found r) == Undetermined PendingEvidence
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

judgeRule :: Inventory -> Map.Map Text (Outcome, [FindingDetail]) -> Map.Map Text [X4Problem] -> LedgerRule -> RuleResult
judgeRule inv annexA found r
  | Just (aOutcome, aDetails) <- Map.lookup (ruleId r) annexA =
      RuleResult (ruleId r) (ruleImplementations r) aOutcome (map findingDetailMessage aDetails) aDetails
  | otherwise =
      RuleResult (ruleId r) (ruleImplementations r) outcome (sort (map describe problems)) (map detailOf (sort problems))
  where
    detailOf p = FindingDetail (describe p) (x4Object p) (x4Page p)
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
    ("X4-IDX-6.4.2.1-11", invRegisteredIntent),
    ("X4P-01", invIsPdfX4p),
    ("X4P-07", invIsPdfX4p),
    ("X4P-08", \i -> invIsPdfX4p i || invProfileRef i),
    ("X4P-09", \i -> invIsPdfX4p i || invProfileRef i),
    ("X4P-10", \i -> invIsPdfX4p i || invProfileRef i),
    ("X4P-11", \i -> invIsPdfX4p i || invProfileRef i),
    ("X4P-12", \i -> invIsPdfX4p i || invProfileRef i),
    ("X4P-13", \i -> invIsPdfX4p i || invProfileRef i),
    ("X4P-14", \i -> invIsPdfX4p i || invProfileRef i),
    ("X4P-16", invIsPdfX4p),
    ("X4P-19", isJust . invPdfxVersion),
    ("X4P-M01", invIsPdfX4p),
    ("X4P-M02", invIsPdfX4p),
    ("X4P-M04", isJust . invPdfxVersion)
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
    -- | pdfxid:GTS_PDFXVersion from the XMP packet, if present
    invPdfxVersion :: !(Maybe Text),
    -- | True when pdfxid:GTS_PDFXVersion == "PDF/X-4p"
    invIsPdfX4p :: !Bool,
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
      invPdfxVersion = pdfxVersion,
      invIsPdfX4p = pdfxVersion == Just "PDF/X-4p",
      invSpotNames = nub (concatMap spots everything)
    }
  where
    pdfxVersion = do
      cat <- catalog
      meta <- field "Metadata" cat
      xmlBytes <- either (const Nothing) Just (decodeObjectStream (resolve objects) meta)
      doc <- either (const Nothing) id (XML.parseXmlPacket xmlBytes)
      let elemChildren el = [c | XML.NElement c <- XML.elChildren el]
          descendants el = el : concatMap descendants (elemChildren el)
          descs =
            [ d
            | rdf <- descendants (XML.docRoot doc),
              XML.elNs rdf == "http://www.npes.org/pdfx/ns/id/" || XML.elNs rdf == "http://www.w3.org/1999/02/22-rdf-syntax-ns#",
              XML.elNs rdf == "http://www.w3.org/1999/02/22-rdf-syntax-ns#" && XML.elName rdf == "RDF",
              d <- elemChildren rdf,
              XML.elNs d == "http://www.w3.org/1999/02/22-rdf-syntax-ns#" && XML.elName d == "Description"
            ]
          nsId = "http://www.npes.org/pdfx/ns/id/"
          scalarText e = T.concat [t | XML.NText t <- XML.elChildren e]
          vals =
            [XML.atValue a | d <- descs, a <- XML.elAttrs d, XML.atNs a == nsId, XML.atName a == "GTS_PDFXVersion"]
              <> [scalarText e | d <- descs, e <- elemChildren d, XML.elNs e == nsId, XML.elName e == "GTS_PDFXVersion"]
      case vals of
        [v] -> Just v
        _ -> Nothing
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

-- | Check PDF/X-4p (ISO 15930-7 Annex A) and external ICC profiles passed by path.
verifyAnnexA :: Objects -> Obj -> Maybe Text -> [BS.ByteString] -> Map.Map Text (Outcome, [FindingDetail])
verifyAnnexA objects trailer mPdfxVersion extBytes =
  Map.fromList $
    [ ("X4P-01", if isPdfX4p then (Conforms, []) else (NotApplicable, [])),
      ("X4P-M01", if isPdfX4p then (Conforms, []) else (NotApplicable, [])),
      ("X4P-M02", if isPdfX4p then (Conforms, []) else (NotApplicable, [])),
      ("X4P-M04", if isPdfX4p then (Conforms, []) else (NotApplicable, [])),
      ("X4P-19", x4p19)
    ]
      <> intentResults
  where
    isPdfX4p = mPdfxVersion == Just "PDF/X-4p"
    extProfiles = rights (map readExternalProfile extBytes)
    resolve' o = case o of
      ORef n -> fromMaybe ONull (IntMap.lookup n objects)
      _ -> o
    arrayOf o = case resolve' o of
      OArr xs -> Just xs
      _ -> Nothing
    catalog = field "Root" trailer >>= Just . resolve'
    rawIntents = maybe [] (maybe [] id . (field "OutputIntents" >=> arrayOf)) catalog
    (>=>) f g x = f x >>= g
    gtsIntents =
      [ (objectNumber raw, resolve' raw)
      | raw <- rawIntents,
        (field "S" (resolve' raw) >>= name . resolve') == Just "GTS_PDFX"
      ]
    x4p19 = case mPdfxVersion of
      Nothing -> (NotApplicable, [])
      Just "PDF/X-4" -> (NotApplicable, [])
      Just "PDF/X-4p" -> (Conforms, [])
      Just _ -> (Violates, [FindingDetail "pdfxid:GTS_PDFXVersion が PDF/X-4p ではありません" Nothing Nothing])
    failAt objNum msg = (Violates, [FindingDetail msg objNum Nothing])
    intentResults = case gtsIntents of
      [(objNum, intentDict)] ->
        let r16 =
              if not isPdfX4p
                then (NotApplicable, [])
                else case field "DestOutputProfile" intentDict of
                  Just _ -> failAt objNum "PDF/X-4p では DestOutputProfile を持てません"
                  Nothing -> (Conforms, [])
            mRefRaw = field "DestOutputProfileRef" intentDict
            refObjNum = (mRefRaw >>= objectNumber) <|> objNum
            (<|>) (Just x) _ = Just x
            (<|>) Nothing y = y
            mRefDict = resolve' <$> mRefRaw
            r07 =
              if not isPdfX4p
                then (NotApplicable, [])
                else case mRefDict of
                  Just d@(ODict _)
                    | all (isJust . (`field` d)) ["ProfileName", "URLs", "CheckSum", "ProfileCS", "ICCVersion"] ->
                        (Conforms, [])
                  _ -> failAt refObjNum "DestOutputProfileRef に必須キーが不足しています"
            refSpecific = case mRefDict of
              Just d@(ODict _) ->
                let mCheckSum = field "CheckSum" d >>= string . resolve'
                    r11 = case mCheckSum of
                      Just cs | BS.length cs == 16 ->
                        if null extBytes
                          then (Undetermined Unreadable, [])
                          else
                            if any (\ep -> epMd5 ep == cs) extProfiles
                              then (Conforms, [])
                              else failAt refObjNum "外部プロファイルの MD5 が CheckSum と一致しません"
                      _ -> failAt refObjNum "CheckSum は 16 バイトの文字列である必要があります"
                    matched = case mCheckSum of
                      Just cs -> case [ep | ep <- extProfiles, epMd5 ep == cs] of
                        (ep : _) -> Just ep
                        [] -> case extProfiles of
                          (ep : _) -> Just ep
                          [] -> Nothing
                      Nothing -> case extProfiles of
                        (ep : _) -> Just ep
                        [] -> Nothing
                    r08 = case field "ProfileName" d >>= string . resolve' >>= pdfText of
                      Just t | not (T.null t) -> case matched of
                        Nothing -> (Undetermined Unreadable, [])
                        Just ep
                          | null (epDescriptions ep) || all (== t) (epDescriptions ep) -> (Conforms, [])
                          | otherwise -> failAt refObjNum "ProfileName が外部プロファイルの記述と一致しません"
                      _ -> failAt refObjNum "ProfileName は空でないテキスト文字列である必要があります"
                    urlArr = field "URLs" d >>= arrayOf
                    urlDicts = case urlArr of
                      Just xs | not (null xs) -> Just (map resolve' xs)
                      _ -> Nothing
                    validFileSpec o = case o of
                      ODict _ ->
                        (field "FS" o >>= name . resolve') == Just "URL"
                          && isJust (field "F" o >>= string . resolve')
                      _ -> False
                    r09 = case urlDicts of
                      Just ds | all validFileSpec ds -> (Conforms, [])
                      _ -> failAt refObjNum "URLs は FS が URL で F が文字列のファイル指定辞書の非空配列である必要があります"
                    hasForbiddenFsKey o = any (isJust . (`field` o)) ["EF", "DOS", "Mac", "Unix"]
                    r10 = case urlDicts of
                      Just ds
                        | any hasForbiddenFsKey ds -> failAt refObjNum "URLs のファイル指定辞書に EF、DOS、Mac、Unix は置けません"
                        | otherwise -> (Conforms, [])
                      Nothing -> (NotApplicable, [])
                    r12 = case field "ProfileCS" d >>= string . resolve' of
                      Just cs | cs `elem` ["GRAY", "CMYK", "RGB "] -> case matched of
                        Nothing -> (Undetermined Unreadable, [])
                        Just ep
                          | epProfileCS ep == cs -> (Conforms, [])
                          | otherwise -> failAt refObjNum "ProfileCS が外部プロファイルの色空間と一致しません"
                      _ -> failAt refObjNum "ProfileCS は GRAY、CMYK、RGB  の 4 バイト文字列である必要があります"
                    r13 = case field "ICCVersion" d >>= string . resolve' of
                      Just ver | BS.length ver == 4 -> case matched of
                        Nothing -> (Undetermined Unreadable, [])
                        Just ep
                          | epIccVersion ep == ver -> (Conforms, [])
                          | otherwise -> failAt refObjNum "ICCVersion が外部プロファイルの版と一致しません"
                      _ -> failAt refObjNum "ICCVersion は 4 バイトの文字列である必要があります"
                    r14 = case field "ColorantTable" d of
                      Just _ -> failAt refObjNum "DestOutputProfileRef に ColorantTable は置けません"
                      Nothing -> (Conforms, [])
                 in [("X4P-08", r08), ("X4P-09", r09), ("X4P-10", r10), ("X4P-11", r11), ("X4P-12", r12), ("X4P-13", r13), ("X4P-14", r14)]
              _ ->
                [ ("X4P-08", (NotApplicable, [])),
                  ("X4P-09", (NotApplicable, [])),
                  ("X4P-10", (NotApplicable, [])),
                  ("X4P-11", (NotApplicable, [])),
                  ("X4P-12", (NotApplicable, [])),
                  ("X4P-13", (NotApplicable, [])),
                  ("X4P-14", (NotApplicable, []))
                ]
         in [("X4P-16", r16), ("X4P-07", r07)] <> refSpecific
      _ ->
        [ (r, (NotApplicable, []))
        | r <- ["X4P-07", "X4P-08", "X4P-09", "X4P-10", "X4P-11", "X4P-12", "X4P-13", "X4P-14", "X4P-16"]
        ]
