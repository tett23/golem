-- | The inlines of a heading in the running heads (root ADR 0791).
module RunningHeadSpec (runningHeadTests) where

import Control.Monad (forM_)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble (HeadingInfo (..))
import Golem.Assemble.Plain (inlineText)
import Golem.Doc.IR
import Golem.Doc.Plain (placedInline)
import Golem.Numerals.Numbering (TitlePiece (..), formatSeparator, formatTitle, numberedTitleText)
import Golem.Project.Style.Types (HeadForm (..), HeadPick (..), RunningContent (..), RunningPart (..), RunningRef (..))
import Golem.Syntax
import Golem.Typeset.Flow.Heads (runningHeadInlines, runningHeadLinesWith)
import Hedgehog (Gen, forAll, property, (===))
import Hedgehog qualified
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

runningHeadTests :: [TestTree]
runningHeadTests =
  [ testCase "root ADR 0791 I1: keep the text of running heads" $
      forM_ [[i] | i <- leaves <> dropped <> map ($ [Text at "題"]) containers] $ \title -> do
        let was = textBefore [title]
        assertEqual (show title) [was | not (T.null was)] (map text (short title)),
    testProperty "root ADR 0791 I1: keep the text of running heads of any title" . property $ do
      titles <- forAll (Gen.list (Range.linear 1 3) genTitle)
      let line = concat [[PartText "　"] <> [PartRef (RefHeading l HeadShort PickFirst) True] | (l, _) <- zip [1 ..] titles]
          was = textBefore (concat [[[Text at "　"], title] | title <- titles])
      map text (linesOf (Nothing, Nothing) (line :| []) [heading l Nothing title | (l, title) <- zip [1 ..] titles]) === [was | not (T.null was)],
    testCase "root ADR 0791 I1: trim the spaces at the ends inside a style and beside what has no text" $ do
      short [strong [Text at "　題 "], Aki at (AkiZw 1), Text at " "] @?= [[strong [Text at "題"], Aki at (AkiZw 1)]]
      short [Text at " ", strong [Text at "　"]] @?= []
      short [IndexMark at (IndexEntry [[Text at "題"]] ["だい"] IndexPoint)] @?= [],
    testCase "root ADR 0791 I1: a heading of a formula alone keeps the formula" $
      short [formula] @?= [[formula]],
    testCase "root ADR 0791 I2: what turns characters upright and a ruby are the text alone" $
      forM_ [(Upright at "SM", "SM"), (Tcy at (TcyLiteral "SM"), "SM"), (Tcy at (TcyNumber 12), "12"), (Number at 12 Nothing, "12"), (ruby [Text at "漢字"], "漢字")] $ \(i, t) ->
        short [i] @?= [[Text at t]],
    testProperty "root ADR 0791 I3: drop anchors from running heads" . property $ do
      title <- forAll genTitle
      let copied = runningHeadInlines False title
      Hedgehog.assert (not (any placedInline copied))
      Hedgehog.assert (not (any linkOrRuby copied)),
    testCase "root ADR 0791 I3: drop anchors from running heads, at the top and inside every inline that holds others" $
      forM_ dropped $ \i -> do
        runningHeadInlines False [Text at "題", i] @?= [Text at "題"]
        forM_ containers $ \around ->
          runningHeadInlines False [around [Text at "題", i]] @?= runningHeadInlines False [around [Text at "題"]],
    testProperty "root ADR 0791 I5: format numbered running heads" . property $ do
      title <- forAll genTitle
      number <- forAll (Gen.element ["1", "第1章", "Chapter 1: "])
      separator <- forAll (Gen.element [Nothing, Just "", Just "：", Just " "])
      titleFormat <- forAll (Gen.maybe (Gen.list (Range.linear 1 5) (Gen.element [TitleText "（", TitleNumber, TitleTitle, TitleSeparator])))
      let copied = runningHeadInlines False title
          numbered = linesOf (separator, titleFormat) ((PartText "|" : PartRef (RefHeading 1 HeadNumbered PickFirst) False : [PartText "|"]) :| []) [heading 1 (Just number) title]
          expected = case titleFormat of
            Just pieces -> formatTitle (\t -> [Text at t]) [Text at number] copied (formatSeparator "ja" separator) pieces
            Nothing -> [Text at (T.dropEnd (T.length (text copied)) (numberedTitleText "ja" separator Nothing number (text copied)))] <> copied
      map joined numbered === [joined ([Text at "|"] <> expected <> [Text at "|"]) | not (T.null (text expected))],
    testCase "root ADR 0791 I5: a title format with the title twice keeps the formula at both" $
      map joined (linesOf (Nothing, Just [TitleTitle, TitleText "・", TitleNumber, TitleText "・", TitleTitle]) ([PartRef (RefHeading 1 HeadNumbered PickFirst) False] :| []) [heading 1 (Just "1") [formula]])
        @?= [[formula, Text at "・1・", formula]]
  ]
  where
    short title = linesOf (Nothing, Nothing) ([PartRef (RefHeading 1 HeadShort PickFirst) False] :| []) [heading 1 Nothing title]
    linesOf titleStyle content = runningHeadLinesWith False (const titleStyle) (Map.fromList [("language", "ja")]) Map.empty Map.empty (RunningLines content) Map.empty
    heading l number title = HeadingInfo l ([Just 1] <$ number) number title "anchor" (FileId 0)
    -- the text of a running head before the ADR: that of its inlines without the spaces at the ends
    textBefore = T.dropAround (`elem` [' ', '\x3000']) . T.concat . map text

text :: [Inline] -> Text
text = foldMap inlineText

-- | The inlines without the empty texts, the texts next to each other one text, whatever their spans.
joined :: [Inline] -> [Inline]
joined = foldr join' []
  where
    join' (Text _ t) rest
      | T.null t = rest
      | Text _ u : more <- rest = Text at (t <> u) : more
      | otherwise = Text at t : rest
    join' i rest = i : rest

linkOrRuby :: Inline -> Bool
linkOrRuby = \case
  Link {} -> True
  Ruby {} -> True
  Kenten _ _ xs -> any linkOrRuby xs
  Color _ _ xs -> any linkOrRuby xs
  CharStyle _ _ xs -> any linkOrRuby xs
  OpenTypeFeatures _ _ _ xs -> any linkOrRuby xs
  FontAxes _ _ _ xs -> any linkOrRuby xs
  FontFallback _ _ xs -> any linkOrRuby xs
  Outlined _ xs -> any linkOrRuby xs
  Lang _ _ xs -> any linkOrRuby xs
  Distribute _ _ xs -> any linkOrRuby xs
  Boxed _ _ xs -> any linkOrRuby xs
  _ -> False

at :: SrcSpan
at = mkSpan (FileId 0) 0 0

strong :: [Inline] -> Inline
strong = CharStyle at "strong"

formula :: Inline
formula = MathInline at "A \\cap B" (MathAtom "A")

ruby :: [Inline] -> Inline
ruby xs = Ruby at () (RubyAnnotation (mapMaybe noRuby xs) "よみ" Nothing defaultRubyOptions)

-- | The inlines that hold no others and stay in a running head, or leave their text there.
leaves :: [Inline]
leaves =
  [ Text at "題",
    Text at "　題 ",
    Text at " ",
    Text at "",
    Upright at "SM",
    Tcy at (TcyLiteral "SM"),
    Tcy at (TcyNumber 12),
    Number at 12 (Just StyleKanji),
    Warichu at "割注",
    Aki at (AkiZw 1),
    Kern at 1,
    Fill at,
    VariationGlyph at '葛' '\xE0100' Nothing,
    InlineUnit at (UnitAttrs Nothing UnitWestern UnitSideways Nothing) "km",
    HideInline at (AkiZw 2),
    QuoteMark at QuoteOpening "“",
    formula,
    TikzInline at "図" [] Nothing
  ]

-- | The inlines that stand for their own place.
dropped :: [Inline]
dropped =
  [ Note at 1 Nothing body,
    Sidenote at 1 Nothing body,
    Endnote at 1 Nothing body,
    IndexMark at (IndexEntry [[Text at "語"]] ["ご"] IndexPoint),
    Cite at [CiteItem "key" Nothing [Text at "前"] []],
    Ref at RefPage "label",
    ChannelItem at (ChannelItemData "terms" Nothing Nothing [Text at "項"]),
    LineBreak at,
    ProofComment at "校正"
  ]
  where
    body = [Block at Nothing Nothing (Paragraph Nothing [Text at "注"])]

-- | The inlines that hold others.
containers :: [[Inline] -> Inline]
containers =
  [ strong,
    Kenten at Nothing,
    Color at "accent",
    OpenTypeFeatures at [(at, "palt")] Nothing,
    FontAxes at Nothing [],
    FontFallback at [],
    Outlined at,
    Link at "https://example.com",
    Lang at "en",
    Resolved at RefTitle "label",
    Distribute at (AkiZw 5),
    Boxed at (InlineBox BoxFit 2 Nothing),
    Boxed at (InlineBox BoxTcy 1 Nothing),
    ruby
  ]

genTitle :: Gen [Inline]
genTitle =
  Gen.recursive
    Gen.choice
    [Gen.list (Range.linear 0 3) (Gen.element (leaves <> dropped))]
    [ do
        around <- Gen.element containers
        inside <- genTitle
        others <- Gen.list (Range.linear 0 2) (Gen.element (leaves <> dropped))
        pure (around inside : others)
    ]
