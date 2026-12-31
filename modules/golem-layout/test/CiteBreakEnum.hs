-- the enumerations are built in the tests that check them, and must not
-- be floated out into values that live as long as the program: those
-- would hold every input checked (docs/adr/0208)
-- -fno-float-in: the other two alone can make wrong code (GHC issue 27886)
{-# OPTIONS_GHC -fno-full-laziness -fno-cse -fno-float-in #-}

{- | The label of a page in the mark of a citation kept with its value
(docs/adr/0277): C1 to C3 on marks after 'あ' set from none to a line's
worth of times, in lines of 8 to 14 em, horizontal and vertical; and L1
to L13 of docs/adr/0209 with C1 and C2 on every small input, a run of the
parts of 'parts' and of the marks of 'citeParts' after 'あ' and before
'い', in lines of 2 to 4 em, tier n holding the runs of n parts. And the
characters of both scripts next to a mark read its text (M1 and M2 of
docs/adr ADR 0298).

The mark is composed from the citation (an 'IR.Cite'); what it was
composed as before the ADR is the text of the mark ('citationText') set
as other text, which the composition of the citation then was.
-}
module CiteBreakEnum (citeBreakTests, citePrDepth) where

import Control.Monad (forM_)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Fixtures (fs, markFormatOf, sp)
import Golem.Doc.Citation (CitePiece (..), citationPieces, citationText)
import Golem.Doc.IR qualified as IR
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Layout.Look (Look (..))
import Golem.Project.Position (Position (..))
import Golem.Syntax.Span (FileId (..), mkSpan)
import Golem.TestSupport.Enum
import LineBreakEnum (Setting (..), advance, composeEnv, normalSettings, paramsOf, parts, placings)
import LineBreakInvariants (Breach (..), Paragraph (..), breaches, bruteLimit)
import System.Environment (lookupEnv)
import Test.Tasty
import Test.Tasty.HUnit
import Text.Read (readMaybe)

-- | An item of a key alone, a helper of the tests (root ADR 0495).
citeItem :: Text -> IR.CiteItem r
citeItem k = IR.CiteItem k Nothing [] []

-- | A citation of one key, numbered 1, at the page given, or at none.
citeOf :: Maybe IR.LocatorValue -> IR.Inline
citeOf v = IR.Cite sp [IR.CiteItem "a" (IR.Locator IR.LocatorPage <$> v) [] []]

-- | The number of the key of a citation: 1 for a, 2 for b, ….
numberOf :: Text -> Maybe Int
numberOf k = lookup k (zip ["a", "b", "c", "d"] [1, 2, 3, 4])

-- | The environment of a setting with the numbers of the keys.
envOf :: Bool -> Setting -> ComposeEnv
envOf vertical s = (composeEnv vertical s) {ceCiteNumber = \_ k -> numberOf k}

-- | The text of a citation: its mark.
markOf :: IR.Inline -> Text
markOf = \case
  IR.Cite _ is -> citationText (citationPieces (const "") [(i, numberOf (IR.citKey i)) | i <- is])
  IR.Text _ t -> t
  _ -> ""

-- | The marks with a page: one page, a range, a page of text and a value with a space.
locatedMarks :: [IR.Inline]
locatedMarks = map (citeOf . Just) [IR.LocNumber 5, IR.LocRange 5 7, IR.LocText "xii", IR.LocText "5 f."]

-- | The labels of a page.
isLabel :: Text -> Bool
isLabel t = t `elem` ["p.", "pp."]

-- | The characters of a box, nothing for a box of none.
charBox :: Item -> Maybe BoxContent
charBox = \case
  Box _ c | not (T.null (bcText c)) -> Just c
  _ -> Nothing

-- | What the line breaking reads of an item.
type Key = (Int, Sp, Sp, Sp, Text, Int, Int)

keyOf :: Item -> Key
keyOf = \case
  Box w c -> (0, w, 0, 0, bcText c, 0, 0)
  Glue w y z _ _ -> (1, w, y, z, "", 0, 0)
  Penalty w p h -> (2, w, 0, 0, "", p, hyphenKind h)
  where
    hyphenKind = \case
      NoHyphen -> 0
      PatternHyphen _ -> 1
      ExplicitHyphen -> 2
      WrapMark _ -> 3
      SoftHyphen _ -> 4

{- | C1 on the items: after each box of a label, a penalty of 10000 and a
glue, then a box; no other break between them.
-}
c1Items :: [Item] -> [Violation]
c1Items its =
  [ Violation "C1" ("after the label " <> show (bcText c) <> " come " <> show (map keyOf (take 3 rest)))
  | (Box _ c : rest) <- tailsOf its,
    isLabel (bcText c),
    not (held rest)
  ]
  where
    held = \case
      Penalty _ p NoHyphen : Glue _ y _ _ _ : Box {} : _ -> p >= infPenalty && y < filStretch
      _ -> False

-- | C1 on the lines: no line but the last ends with a label.
c1Lines :: [Line] -> [Violation]
c1Lines ls =
  [ Violation "C1" ("line " <> show (k + 1) <> " ends with the label " <> show (bcText c))
  | (k, l) <- zip [0 :: Int ..] (drop 1 (reverse ls)),
    Just c <- [lastChar l],
    isLabel (bcText c)
  ]
  where
    lastChar l = case reverse (mapMaybe charBox (lineItems l)) of
      c : _ -> Just c
      [] -> Nothing

{- | C2: the items are those of the text of the marks set as other text
(the composition before the ADR) with one penalty of 10000 put before the
glue after each label, and nothing else: the widths, the stretch and the
shrink as they were. Where the composition before already put one there
(a prohibition across the space, golem-layout ADR 0028), none is added.
-}
c2Items :: [Item] -> [Item] -> [Violation]
c2Items its before
  | map keyOf its /= map keyOf want = [Violation "C2" ("the items are " <> show (map keyOf its) <> ", not " <> show (map keyOf want))]
  | otherwise = []
  where
    want = held before
    held = \case
      b@(Box _ c) : rest@(Glue {} : _) | isLabel (bcText c) -> b : Penalty 0 infPenalty NoHyphen : held rest
      x : rest -> x : held rest
      [] -> []

tailsOf :: [a] -> [[a]]
tailsOf xs = case xs of
  [] -> []
  _ : rest -> xs : tailsOf rest

-- * the marks in lines of 8 to 14 em

-- | The inlines of a paragraph: 'あ' n times, the mark, and 'い' twice.
markParagraph :: Int -> IR.Inline -> [IR.Inline]
markParagraph n mark = [IR.Text sp (T.replicate n "あ") | n > 0] <> [mark, IR.Text sp "いい"]

-- | The same with the mark as text: the composition before the ADR.
asText :: [IR.Inline] -> [IR.Inline]
asText = map (\i -> case i of IR.Cite {} -> IR.Text sp (markOf i); _ -> i)

-- | The settings of the defaults.
plain :: Setting
plain = Setting True False False Nothing

-- | The items of a paragraph and those of it before the ADR.
itemsBoth :: Bool -> Setting -> [IR.Inline] -> ([Item], [Item])
itemsBoth vertical s is = let env = envOf vertical s in (fst (composeInlines env is), fst (composeInlines env (asText is)))

-- | Every mark of the unit tests broken in every line of 8 to 14 em after every number of 'あ'.
inLines :: [IR.Inline] -> ([Item] -> [Item] -> Breaks -> [Violation]) -> Assertion
inLines marks check =
  case [ (vertical, w, n, markOf m, vs)
       | m <- marks,
         vertical <- [False, True],
         w <- [8 .. 14 :: Int],
         n <- [0 .. w],
         let (its, before) = itemsBoth vertical plain (markParagraph n m)
             br = breakParagraph defaultParams (const (fromIntegral w * fs)) its
             vs = check its before br,
         not (null vs)
       ] of
    [] -> pure ()
    (vertical, w, n, m, vs) : _ -> assertFailure ((if vertical then "vertical, " else "horizontal, ") <> show w <> " em, " <> show n <> " あ, " <> show m <> ": " <> unlines [violationRule v <> ": " <> violationDetail v | v <- vs])

-- * every small input

-- | A part of a run: text, or a citation.
data Part = PText !Text | PCite !IR.Inline
  deriving stock (Eq, Show)

-- | The marks of the runs: those with a page, and one of two numbers.
citeParts :: [Part]
citeParts = map PCite (locatedMarks <> [IR.Cite sp [citeItem "a", citeItem "c"]])

-- | A paragraph: its setting, its expansion, the width of its lines in em, and its parts.
data Input = Input
  { inSetting :: !Setting,
    inExpansion :: !Bool,
    inWidth :: !Int,
    inPre :: !Int,
    inRun :: ![Part],
    inPost :: !Int
  }
  deriving stock (Eq, Show)

-- | The text of a part: a citation its mark.
partText :: Part -> Text
partText = \case
  PText t -> t
  PCite c -> markOf c

{- | The inlines of an input: 'あ' before the run, the run in its language
span, consecutive text parts one text, 'い' after it.
-}
inputInlines :: Input -> [IR.Inline]
inputInlines i =
  [IR.Text sp (T.replicate (inPre i) "あ") | inPre i > 0]
    <> maybe run (\l -> [IR.Lang sp l run]) (sLang (inSetting i))
    <> [IR.Text sp (T.replicate (inPost i) "い") | inPost i > 0]
  where
    run = go (inRun i)
    go = \case
      [] -> []
      PCite c : rest -> c : go rest
      ps -> let (ts, rest) = span isText ps in IR.Text sp (T.concat (map partText ts)) : go rest
    isText = \case
      PText _ -> True
      _ -> False

{- | The violations of an input: L1 to L13 of docs/adr/0209, C1 and C2,
C2 on every input (M1 of docs/adr ADR 0298).
-}
violations :: Input -> [Violation]
violations i =
  let env = envOf False (inSetting i)
      is = inputInlines i
      its = fst (composeInlines env is)
      before = fst (composeInlines env (asText is))
      ps = paramsOf (inSetting i) (inExpansion i) its
      width = fromIntegral (inWidth i) * fs
      br = breakParagraph ps (const width) its
      p =
        Paragraph
          { pText = T.replicate (inPre i) "あ" <> T.concat (map partText (inRun i)) <> T.replicate (inPost i) "い",
            pCode = "",
            pSize = fs,
            pWidth = width,
            pStrict = sStrict (inSetting i),
            pItems = its,
            pParams = ps,
            pBreaks = br,
            pAdvance = advance,
            pNumberUnit = 10000
          }
   in [Violation (show (breachOf b)) (show (breachLine b) <> ": " <> breachWhy b) | b <- breaches bruteLimit p] <> c1Items its <> c1Lines (brLines br) <> c2Items its before

-- | The inputs of a run: every setting of its normal form, placing in lines of 2 to 4 em and expansion.
inputsOf :: [Part] -> [Input]
inputsOf run =
  [ Input s e w pre run post
  | s <- normalSettings (map partText run),
    (pre, post, ws) <- placings 4,
    w <- ws,
    e <- [False, True]
  ]

{- | Every input whose run has a citation, tier n holding those of the runs
of n parts: the runs without one are those of docs/adr/0209.
-}
inputT :: Tiers Input
inputT =
  let Tiers xss = listsOf (Tiers [map PText parts <> citeParts])
   in Tiers (map (concatMap inputsOf . filter (any isCite)) xss)
  where
    isCite = \case
      PCite _ -> True
      _ -> False

{- | The parts of the runs: GOLEM_ENUM_CITE_DEPTH, or 'citePrDepth' on pull
requests.
-}
depthOf :: IO Int
depthOf =
  lookupEnv "GOLEM_ENUM_CITE_DEPTH" >>= \case
    Nothing -> pure citePrDepth
    Just "" -> pure citePrDepth
    Just s -> case readMaybe s of
      Just n | n >= 0 -> pure n
      _ -> assertFailure ("GOLEM_ENUM_CITE_DEPTH is not a whole number of 0 or more: " <> show s)

-- | The parts of the runs of pull requests.
citePrDepth :: Int
citePrDepth = 2

-- * the characters of both scripts next to a mark (docs/adr ADR 0298)

{- | Each character of the boxes of items, and whether its box is one of a
Latin word (a box of 'bcExpandable'); soft hyphens left out.
-}
rolesOf :: [Item] -> [(Char, Bool)]
rolesOf its = [(ch, bcExpandable c) | Box _ c <- its, ch <- T.unpack (bcText c), ch /= '\xAD']

{- | M2: the characters of a paragraph in a span (or in none) are in Latin
words as those of it with each mark set as its text.
-}
m2Of :: Maybe Text -> [IR.Inline] -> [Violation]
m2Of l is =
  let (its, before) = itemsBoth False plain (maybe is (\x -> [IR.Lang sp x is]) l)
   in [Violation "M2" (show (rolesOf its) <> ", not " <> show (rolesOf before)) | rolesOf its /= rolesOf before]

-- | A text, and the citations of a and of b.
txt :: Text -> IR.Inline
txt = IR.Text sp

citeA, citeB :: IR.Inline
citeA = IR.Cite sp [citeItem "a"]
citeB = IR.Cite sp [citeItem "b"]

-- | The rows of 「今の振る舞い」 of the ADR, in their order.
m2Rows :: [[IR.Inline]]
m2Rows =
  [ [txt "あ—", citeA, txt "い"],
    [txt "あ", citeA, txt "—い"],
    [txt "あ“", citeA, txt "”い"],
    [txt "あ", citeA, txt "’い"],
    [txt "あ", citeA, txt "–", citeB, txt "い"],
    [txt "see “", citeA, txt "” and"],
    [txt "as in ", citeA, txt "— and"],
    [txt "power—", citeA],
    [citeA, txt "’s"]
  ]

{- | The places of a character of both scripts next to a mark (the boundary
inputs of the ADR): each of them right before a mark, right after one and
between two; on its other side a Japanese character, a Latin word, a
letter, a space or the end of the paragraph; beyond the mark nothing, い
or b; nothing, a soft hyphen or an index mark between it and the mark;
every kind of mark.
-}
m2Places :: [[IR.Inline]]
m2Places =
  concat
    [ [ [txt (opp <> T.singleton d <> shy)] <> index <> [mark] <> farText,
        farText <> [mark] <> index <> [txt (shy <> T.singleton d <> opp)],
        farText <> [mark] <> index <> [txt (shy <> T.singleton d <> shy)] <> index <> [citeB] <> farText
      ]
    | d <- "—–’”“‘",
      mark <- marks,
      opp <- ["あ", "power", "s", " ", ""],
      far <- ["", "い", "b"],
      let farText = [txt far | not (T.null far)],
      (shy, index) <- [("", []), ("\xAD", []), ("", [indexMark])]
    ]
  where
    marks = citeOf Nothing : locatedMarks <> [IR.Cite sp [citeItem "a", citeItem "c"]]
    indexMark = IR.IndexMark sp (IR.IndexEntry [[IR.Text sp "x"]] [] IR.IndexPoint)

-- A formatter oracle using the existing public mark formats; ordinal-en is
-- specific to bibliography templates and is checked independently here.
firstNoteText :: Maybe Text -> Int -> Text
firstNoteText selected n = case selected of
  Nothing -> decimal
  Just "ordinal-en" | n > 0 -> decimal <> if n `mod` 100 `elem` [11, 12, 13] then "th" else case n `mod` 10 of 1 -> "st"; 2 -> "nd"; 3 -> "rd"; _ -> "th"
  Just name -> case markFormatOf ("{n:" <> name <> "}") of
    Right (MarkFormat pre notation suf) -> markPartsText (markParts False pre notation (toInteger n) suf)
    Left _ -> decimal
  where
    decimal = T.pack (show n)

firstNoteEnv :: Bool -> Position -> Maybe Text -> Int -> Int -> NoteChannel -> ComposeEnv
firstNoteEnv vertical scriptPosition notation n count channel =
  let base = envOf vertical plain
      width c = if c <= '\x7f' then 1 / 2 else 1
   in base {ceLook = (ceLook base) {lkPosition = scriptPosition}, ceAdvance = const width, ceWordAdvance = \_ -> sum . map width . T.unpack, ceCitePieces = \_ _ -> Just [CiteText "前掲注(", CiteNoteNumber sp n notation (Just (firstNoteText notation n)), CiteText ")"], ceCiteNoteRefOf = \_ _ -> Just (channel, n), ceMarkReserve = Just (if channel == ChannelNote then (count, 0) else (0, count))}

firstNoteBox :: ComposeEnv -> IO (Sp, BoxContent, MarkNumber)
firstNoteBox env = case [(w, c, mn) | Box w c <- fst (composeInlines env [citeOf Nothing]), Just mb <- [bcMark c], Just mn <- [mbNumber mb]] of
  [found] -> pure found
  found -> assertFailure (show (length found) <> " reference boxes")

ordinaryNumber :: ComposeEnv -> Text -> [Item]
ordinaryNumber env text = fst (composeInlines env {ceCitePieces = \_ _ -> Just [CiteText text], ceCiteNoteRefOf = \_ _ -> Nothing} [citeOf Nothing])

firstNoteTests :: [TestTree]
firstNoteTests =
  [ testCase "root ADR 0470 I5: notation and maximum reserve survive late renumbering in both directions and script positions" $
      forM_ [(vertical, scriptPosition, glyphsAvailable, notation, n, channel) | vertical <- [False, True], scriptPosition <- [PositionNormal, PositionSuperscript, PositionSubscript], glyphsAvailable <- [False, True], (notation, n) <- [(Nothing, 12), (Just "kanji", 12), (Just "circled", 12), (Just "ordinal-en", 12), (Just "unknown", 12), (Just "circled", 60), (Just "ordinal-en", 0)], channel <- [ChannelNote, ChannelSidenote]] $ \(vertical, scriptPosition, glyphsAvailable, notation, n, channel) -> do
        let env = (firstNoteEnv vertical scriptPosition notation n 60 channel) {ceScriptGlyphs = \_ _ -> glyphsAvailable}
        (w, c, mn) <- firstNoteBox env
        mnChannel mn @?= channel
        mnNumber mn @?= n
        mnCall mn @?= False
        mnBare mn @?= True
        mnCiteNotation mn @?= notation
        bcText c @?= firstNoteText notation n
        let widths = [sum [width | Box width _ <- ordinaryNumber env (firstNoteText notation k)] | k <- [1 .. 60]]
        w @?= maximum widths
        case [x | Box _ x <- ordinaryNumber env (firstNoteText notation n)] of
          control : _ -> bcLook c @?= bcLook control
          [] -> assertFailure "no ordinary glyphs"
        let updated = renumberMark env (\_ _ -> 2) c
        bcText updated @?= firstNoteText notation 2
        case bcMark updated >>= mbNumber of
          Just next -> do
            mnNumber next @?= 2
            mnCiteNotation next @?= notation
          Nothing -> assertFailure "renumbering lost citation metadata"
        assertBool "no automatic tate-chu-yoko" (all (\(kind, _, _) -> kind /= fromEnum KindTcy) (maybe [] mbParts (bcMark updated)))
        bcEdgeStart updated @?= bcEdgeStart c
        bcEdgeEnd updated @?= bcEdgeEnd c,
    testCase "root ADR 0470 I5: occurrence lookup is structural across repeated shaping and inline containers" $
      forM_ [False, True] $ \vertical -> do
        let mark = IR.Cite sp [citeItem "a"]
            sources = [mark, IR.Text sp " ", IR.Lang sp "en" [IR.CharStyle sp "body" [mark, IR.Text sp " ", mark]]]
            env = (envOf vertical plain) {ceCitePieces = \_ _ -> Just [CiteText "G"], ceCitePiecesAt = Just (\n _ _ -> Just [CiteText (T.pack (show n))]), ceCiteOrdinal = 4}
            ordinary = [IR.Text sp "4 5 6"]
        displayedInlines env sources @?= "4 5 6"
        map keyOf (fst (composeInlines env sources)) @?= map keyOf (fst (composeInlines env ordinary))
        displayedInlines env sources @?= "4 5 6",
    testCase "root ADR 0470 I5: occurrence lookup follows ruby segments and falls back when absent" $ do
      let mark = IR.Cite sp [citeItem "a"]
          sources = [IR.Ruby sp () (IR.RubyAnnotation [mark] "a" Nothing IR.defaultRubyOptions), IR.Ruby sp () (IR.RubyAnnotation [mark] "b" Nothing IR.defaultRubyOptions), mark]
          env = (envOf False plain) {ceCitePieces = \_ _ -> Just [CiteText "G"], ceCitePiecesAt = Just (\n _ _ -> if n == 1 then Nothing else Just [CiteText (T.pack (show n))])}
      displayedInlines env sources @?= "2"
      displayedInlines env {ceCitePiecesAt = Nothing} sources @?= "G",
    testCase "root ADR 0470 I5: occurrence text edges agree with the actual glyphs on both shaping passes" $
      forM_ [False, True] $ \vertical -> do
        let mark = IR.Cite sp [citeItem "a"]
            sources = [mark, IR.Text sp "—", mark, IR.Text sp "—", mark]
            env = (envOf vertical plain) {ceCitePieces = \_ _ -> Just [CiteText "G"], ceCitePiecesAt = Just (\n _ _ -> Just [CiteText (if n == 1 then "あ" else "A")])}
        displayedInlines env sources @?= "A—あ—A"
        map keyOf (fst (composeInlines env sources)) @?= map keyOf (fst (composeInlines env (map (IR.Text sp) ["A", "—", "あ", "—", "A"]))),
    testCase "root ADR 0470 I5: the first-note target identity selects its current number instead of the citation source or stale text" $ do
      let target = mkSpan (FileId 9) 70 80
          env = (firstNoteEnv False PositionNormal (Just "kanji") 12 60 ChannelNote) {ceCitePieces = \_ _ -> Just [CiteNoteNumber target 12 (Just "kanji") (Just "十二")], ceCiteNoteRefOf = \source _ -> if source == target then Just (ChannelSidenote, 17) else Nothing, ceMarkReserve = Just (0, 60)}
      (_, c, mn) <- firstNoteBox env
      mnChannel mn @?= ChannelSidenote
      mnNumber mn @?= 17
      bcText c @?= "十七",
    testCase "root ADR 0470 I5: an out-of-range late number retains its notation and temporary Arabic orientation" $ do
      let env = firstNoteEnv True PositionNormal (Just "circled") 12 60 ChannelNote
      (w, c, _) <- firstNoteBox env
      let updated = renumberMark env (\_ _ -> 60) c
      bcText updated @?= "60"
      boxKind updated @?= KindRotated
      case bcMark updated >>= mbNumber of
        Just next -> mnCiteNotation next @?= Just "circled"
        Nothing -> assertFailure "range fallback lost its metadata"
      assertBool "the Arabic fallback fits the reserve" (sum [width | Box width _ <- ordinaryNumber env "60"] <= w),
    testCase "root ADR 0470 I5: a non-page-local value keeps the existing text items including its surrounding text" $
      forM_ [(vertical, notation) | vertical <- [False, True], notation <- [Nothing, Just "kanji", Just "circled", Just "ordinal-en"]] $ \(vertical, notation) -> do
        let env = (firstNoteEnv vertical PositionNormal notation 12 25 ChannelNote) {ceCiteNoteRefOf = \_ _ -> Nothing}
            text = "前掲注(" <> firstNoteText notation 12 <> ")"
        map keyOf (fst (composeInlines env [citeOf Nothing])) @?= map keyOf (ordinaryNumber env text),
    testCase "root ADR 0470 I5: a one-number reserve preserves ordinary outside spacing and explicit tracking" $
      forM_ [(vertical, trackingAmount, notation) | vertical <- [False, True], trackingAmount <- [0, 100], notation <- [Nothing, Just "kanji", Just "circled", Just "ordinal-en"]] $ \(vertical, trackingAmount, notation) -> do
        let base = firstNoteEnv vertical PositionNormal notation 1 1 ChannelNote
            env = base {ceLook = (ceLook base) {lkTracking = trackingAmount}, ceCitePieces = \_ _ -> Just [CiteText "漢", CiteNoteNumber sp 1 notation (Just (firstNoteText notation 1)), CiteText "字"]}
        map keyOf (fst (composeInlines env [citeOf Nothing])) @?= map keyOf (ordinaryNumber env ("漢" <> firstNoteText notation 1 <> "字")),
    testCase "root ADR 0470 I5: deferred references add no note call and retain the old four-field reference constructor" $ do
      let env = (firstNoteEnv True PositionNormal Nothing 12 25 ChannelNote) {ceNoteRefOf = \_ -> Just (ChannelNote, 12)}
          inlines = [IR.Note sp 1 Nothing (IR.noteBody sp [txt "body"]), citeOf Nothing, IR.Resolved sp IR.RefNumber "target" []]
          marks = [mn | Box _ c <- fst (composeInlines env inlines), Just mb <- [bcMark c], Just mn <- [mbNumber mb]]
      length (filter mnCall marks) @?= 1
      length marks @?= 3
      assertBool "legacy constructor survives" (MarkNumber ChannelNote 12 False True `elem` marks)
  ]

citeBreakTests :: TestTree
citeBreakTests =
  testGroup
    "the label of a page kept with its value (docs/adr/0277)"
    [ testGroup "first-note reserve" firstNoteTests,
      testCase "root ADR 0470 I5: a deferred first-note number reserves a renumberable reference box" $ do
        let env = (envOf True plain) {ceCitePieces = \_ _ -> Just [CiteNoteNumber sp 12 Nothing (Just "12")], ceCiteNoteRefOf = \_ _ -> Just (ChannelNote, 12), ceMarkReserve = Just (25, 0)}
            references = [mn | Box _ c <- fst (composeInlines env [citeOf Nothing]), Just mb <- [bcMark c], Just mn <- [mbNumber mb]]
        length references @?= 1,
      testCase "root ADR 0480 I2: formatted locators preserve the value look and internal candidates" $
        forM_ [False, True] $ \vertical -> do
          let env = (envOf vertical plain) {ceCitePieces = \_ _ -> Just [CiteLocatorFormatted "p." " " "alpha beta-gamma" False]}
              its = fst (composeInlines env [citeOf Nothing])
          assertBool "locator is not a user no-break range" (not (any (lkNoBreak . bcLook) [c | Box _ c <- its])),
      testCase "root ADR 0480 I2: before labels change only their joining candidate" $
        forM_ [(vertical, locatorValue) | vertical <- [False, True], locatorValue <- ["alpha beta", "5–7", "alpha-beta", "al\xADpha beta"]] $ \(vertical, locatorValue) -> do
          let render pieces = fst (composeInlines (envOf vertical plain) {ceCitePieces = \_ _ -> Just pieces} [citeOf Nothing])
              its = render [CiteLocatorFormatted "p." " " locatorValue False]
              before = render [CiteText ("p. " <> locatorValue)]
          c2Items its before @?= [],
      testCase "root ADR 0480 I2: after labels preserve internal candidates and protect only their gap" $
        forM_ [(vertical, locatorValue) | vertical <- [False, True], locatorValue <- ["alpha beta", "5–7", "alpha-beta", "al\xADpha beta"]] $ \(vertical, locatorValue) -> do
          let render pieces = fst (composeInlines (envOf vertical plain) {ceCitePieces = \_ _ -> Just pieces} [citeOf Nothing])
              its = render [CiteLocatorFormatted "p." " " locatorValue True]
              before = render [CiteText (locatorValue <> " p.")]
              lastGap = last [i | (i, Glue _ stretch _ _ _) <- zip [0 :: Int ..] before, stretch < filStretch]
              (front, back) = splitAt lastGap before
              expected = case reverse front of
                Penalty _ p _ : _ | p >= infPenalty -> before
                _ -> front <> [Penalty 0 infPenalty NoHyphen] <> back
          map keyOf its @?= map keyOf expected,
      testCase "root ADR 0480 I2: every literal delimiter space retains its width" $
        forM_ [(vertical, labelAfter, n) | vertical <- [False, True], labelAfter <- [False, True], n <- [1 .. 4]] $ \(vertical, labelAfter, n) -> do
          let render gap = fst (composeInlines (envOf vertical plain) {ceCitePieces = \_ _ -> Just [CiteLocatorFormatted "p." gap "alpha beta" labelAfter]} [citeOf Nothing])
              spaces its = [w | Glue w y _ _ _ <- its, y < filStretch]
              one = spaces (render " ")
              many = spaces (render (T.replicate n " "))
          length many @?= length one + n - 1
          case one of
            spaceWidth : _ -> sum many @?= sum one + fromIntegral (n - 1) * spaceWidth
            [] -> assertFailure "fixture has no ordinary spaces",
      testCase "root ADR 0480 I2: empty gaps do not split a shaped word and empty labels add no hold" $
        forM_ [(vertical, labelAfter, label, gap) | vertical <- [False, True], labelAfter <- [False, True], (label, gap) <- [("p", ""), ("", ""), ("", " ")]] $ \(vertical, labelAfter, label, gap) -> do
          let piece = CiteLocatorFormatted label gap "alpha beta-gamma" labelAfter
              render pieces = fst (composeInlines (envOf vertical plain) {ceCitePieces = \_ _ -> Just pieces} [citeOf Nothing])
          map keyOf (render [piece]) @?= map keyOf (render [CiteText (citationText [piece])]),
      testCase "root ADR 0480 I2: long values break internally while their label remains attached" $
        forM_ [(vertical, labelAfter) | vertical <- [False, True], labelAfter <- [False, True]] $ \(vertical, labelAfter) -> do
          let env = (envOf vertical plain) {ceCitePieces = \_ _ -> Just [CiteLocatorFormatted "p." " " "alpha beta gamma" labelAfter]}
              its = fst (composeInlines env [citeOf Nothing])
              ls = brLines (breakParagraph defaultParams (const (6 * fs)) its)
              textOf line = T.concat [bcText c | Box _ c <- lineItems line]
          assertBool "the value has an internal line break" (length ls > 1)
          assertBool (show (map textOf ls)) (all ((/= "p.") . textOf) ls),
      testCase "root ADR 0480 I2: invalid soft hyphens retain their diagnostics" $
        forM_ ["a\xAD.", "alpha \xAD beta"] $ \locatorValue -> do
          let render pieces = softHyphenSites (envOf False plain) {ceCitePieces = \_ _ -> Just pieces} [citeOf Nothing]
              piece = CiteLocatorFormatted "p." " " locatorValue False
          render [piece] @?= render [CiteText (citationText [piece])],
      testCase "root ADR 0480 I2: soft hyphens keep their joined-word context across formatted fields" $
        forM_ [[CiteLocatorFormatted "p." " " "alpha\xAD" False, CiteText "beta"], [CiteText "alpha", CiteLocatorFormatted "" "" "\xAD\&beta" False]] $ \pieces -> do
          let env given = (envOf False plain) {ceCitePieces = \_ _ -> Just given}
              ordinary = [CiteText (citationText pieces)]
          c2Items (fst (composeInlines (env pieces) [citeOf Nothing])) (fst (composeInlines (env ordinary) [citeOf Nothing])) @?= []
          softHyphenSites (env pieces) [citeOf Nothing] @?= softHyphenSites (env ordinary) [citeOf Nothing],
      testCase "C1: no line ends with the label of a page, in lines of 8 to 14 em, horizontal and vertical" $
        inLines locatedMarks (\its _ br -> c1Items its <> c1Lines (brLines br)),
      testCase "C1: before the ADR, the marks of the unit tests broke after the label in some of these lines"
        $ assertBool "no input broke after the label"
        $ or
          [ not (null (c1Lines (brLines (breakParagraph defaultParams (const (fromIntegral w * fs)) before))))
          | m <- locatedMarks,
            vertical <- [False, True],
            w <- [8 .. 14 :: Int],
            n <- [0 .. w],
            let (_, before) = itemsBoth vertical plain (markParagraph n m)
          ],
      testCase "C2: the items are those before the ADR with a penalty of 10000 before the glue after the label, and only that" $
        inLines locatedMarks (\its before _ -> c2Items its before),
      testCase "C3: the items of a mark without a page are those before the ADR" $
        inLines [citeOf Nothing, IR.Cite sp (map citeItem ["a", "b", "c"]), IR.Cite sp (map citeItem ["a", "d"])] (\its before _ -> [Violation "C3" (show (map keyOf its)) | map keyOf its /= map keyOf before]),
      testCase "C3: a mark of two items, one with a page: the break after the separator ; stays" $ do
        let mark = IR.Cite sp [IR.CiteItem "a" (Just (IR.Locator IR.LocatorPage (IR.LocNumber 5))) [] [], citeItem "b"]
            (its, before) = itemsBoth False plain [mark]
        markOf mark @?= "[1, p. 5; 2]"
        c2Items its before @?= []
        length [() | Box {} : Glue {} : _ <- tailsOf its] @?= 2,
      testCase "C2: a predicate test, the items before the ADR break C2 and C1" $ do
        let (_, before) = itemsBoth False plain (markParagraph 0 (citeOf (Just (IR.LocNumber 5))))
        map violationRule (c2Items before before) @?= ["C2"]
        map violationRule (c1Items before) @?= ["C1"],
      testCase "M2 (docs/adr ADR 0298): the rows of the ADR put the same characters in Latin words with the mark and with its text" $
        case [(is, vs) | is <- m2Rows, let vs = m2Of Nothing is, not (null vs)] of
          [] -> pure ()
          found -> assertFailure (unlines [show (map markOf is) <> ": " <> unwords (map violationDetail vs) | (is, vs) <- found]),
      testCase "M2 (docs/adr ADR 0298): a character of both scripts before, after and between marks, in no span, [lang en] and [lang ja]" $
        case [(l, is, vs) | l <- [Nothing, Just "en", Just "ja"], is <- m2Places, let vs = m2Of l is, not (null vs)] of
          [] -> pure ()
          found -> assertFailure (unlines [show l <> " " <> show (map markOf is) <> ": " <> unwords (map violationDetail vs) | (l, is, vs) <- take 8 found] <> show (length found) <> " inputs"),
      testCase "M2: a predicate test, a dash of a Latin word and one of Japanese differ" $
        rolesOf (fst (itemsBoth False plain [txt "a—b"])) /= rolesOf (fst (itemsBoth False plain [txt "あ—い"])) @?= True,
      testCase "M1 (docs/adr ADR 0298): L1 to L13 of docs/adr/0209, C1 and C2 hold for every input up to GOLEM_ENUM_CITE_DEPTH parts, none left out" $ do
        depth <- depthOf
        case checkAllPar depth inputT violations of
          Failed k i vs -> assertFailure ("the smallest input that breaks an invariant has " <> show k <> " parts: " <> show i <> "\n" <> unlines [violationRule v <> ": " <> violationDetail v | v <- vs])
          Passed _ -> pure ()
    ]
