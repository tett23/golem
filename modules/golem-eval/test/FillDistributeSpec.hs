-- | [fill] and [distribute] (root ADR 0491): their IR and the errors of how they are written.
module FillDistributeSpec (tests) where

import Data.Maybe (isJust)
import Data.Text (Text)
import Golem.Doc.IR
import Golem.Eval.Builtin (BuiltinInline (..), parseBuiltin, pluginCommandName)
import Golem.Eval.File.Context (EvalContext (ctxSource), Overrides (..), Space (..), noOverrides)
import Golem.Eval.PdfStatic (pdfSourceDiagnostics)
import Golem.Parser (parseAst)
import Golem.Project.Style.Types (defaultStyle)
import Golem.Syntax (FileId (..))
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | The inlines of the paragraphs of a source.
paragraphsOf :: Text -> [[Inline]]
paragraphsOf src = [is | Block _ _ _ (Paragraph _ is) <- resultBlocks (evalResult baseCtx src)]

-- | The inlines without their spans, as a shape to compare.
data Shape = SText Text | SFill | SDist AkiAmount [Shape] | SRuby [([Shape], Maybe Text)] | SWarichu Text | STcy Text | SStyle Text [Shape] | SBreak | SOther
  deriving stock (Eq, Show)

shape :: InlineF r -> Shape
shape = \case
  Text _ t -> SText t
  Fill _ -> SFill
  Distribute _ w xs -> SDist w (map shape xs)
  Ruby _ _ a -> SRuby [(map shape (raBase a), Just (raReading a))]
  Warichu _ t -> SWarichu t
  Tcy _ (TcyLiteral t) -> STcy t
  CharStyle _ n xs -> SStyle n (map shape xs)
  LineBreak _ -> SBreak
  _ -> SOther

shapes :: Text -> [[Shape]]
shapes = map (map shape) . paragraphsOf

-- | The codes and messages of the diagnostics of a source.
diags :: Text -> [(Text, Text)]
diags src = [(c, m) | (c, m, _, _) <- map diagSite (fst (evalSource baseCtx src))]

codes :: Text -> [Text]
codes = map fst . diags

distributeHint :: Text
distributeHint = "。[distribute 5zw: 語句] のように、幅を一つと語句を書きます"

tests :: TestTree
tests =
  testGroup
    "root ADR 0491: [fill] and [distribute]"
    [ testCase "root ADR 0589 I1, I2: a private slot has no evaluated content or diagnostics" $ do
        let source = "Before [hide: PRIVATE [unknown-private: nested] [= 1 / 0]] after.\n"
        codes source @?= []
        case paragraphsOf source of
          [[Text _ "Before ", HideInline _ (AkiZw w), Text _ " after."]] -> w @?= 4
          paragraphs -> assertFailure (show paragraphs),
      testCase "root ADR 0589 I1, I2: a private body does not read its figure" $ do
        let source = "@hide height=12pt\n:::\n@figure \"PRIVATE.svg\"\n\nPrivate body.\n:::\n"
        codes source @?= []
        case resultBlocks (evalResult baseCtx source) of
          [Block _ Nothing _ (HideBlock Nothing (AkiAbs h))] -> h @?= 786432
          bs -> assertFailure (show bs),
      testCase "root ADR 0589 I5: invalid hide dimensions and empty slots fail" $ do
        codes "[hide width=0zw: PRIVATE]\n" @?= ["G02346"]
        codes "[hide: ]\n" @?= ["G02346"]
        codes "@hide height=12pt\n" @?= ["G02347"]
        codes "@hide page=1 x=3pt y=5pt width=10pt height=8pt\n:::\n@figure \"PRIVATE.svg\"\n\n:::\n" @?= ["G02347"],
      testCase "root ADR 0589 I5: consecutive page directives do not acquire the next paragraph" $ do
        let source = "@hide page=1 x=0pt y=30pt width=20pt height=8pt\n@hide page=2 x=3pt y=7pt width=9pt height=3pt\nVisible.\n"
        codes source @?= []
        case map blockBody (resultBlocks (evalResult baseCtx source)) of
          [HidePage 1 _ _ _ _, HidePage 2 _ _ _ _, Paragraph _ [Text _ "Visible."]] -> pure ()
          bs -> assertFailure (show bs),
      testCase "root ADR 0516 I1, I2: only the built-in fill in the local paragraph style is diagnosed" $ do
        let src = "@style-def paragraph title fit-characters=4\n\n@style title\n門[fill]扉\n"
            (file, _, _) = parseAst (FileId 1) src
            findings overrides = map diagCodeText (pdfSourceDiagnostics defaultStyle (ctxSource baseCtx) overrides file)
        findings noOverrides @?= ["G07147"]
        findings (noOverrides {ovListed = [(InlineSpace, "fill", 0)]}) @?= [],
      testCase "root ADR 0516 I1: next-style follows the file's line separator setting" $ do
        let src = "@manifest paragraph-separator=line\n@style-def paragraph body next-style=title\n@style-def paragraph title fit-characters=4\n\n序文\n門[fill]扉\n"
            (file, _, _) = parseAst (FileId 1) src
        map diagCodeText (pdfSourceDiagnostics defaultStyle (ctxSource baseCtx) noOverrides file) @?= ["G07147"],
      testCase "root ADR 0516 I1, I5: a break cancels an inherited style only at the break" $ do
        let src = "@style-def paragraph body next-style=title\n@style-def paragraph title fit-characters=4\n\n序文\n\n@page-break\n門[fill]扉\n\n秋[fill]風\n"
            (file, _, _) = parseAst (FileId 1) src
            findings = pdfSourceDiagnostics defaultStyle (ctxSource baseCtx) noOverrides file
        [(code, start, end) | (code, _, start, end) <- map diagSite findings] @?= [("G07147", 125, 131)],
      testCase "root ADR 0491: [fill] is a Fill between the texts" $ do
        shapes "本文[fill]署名\n" @?= [[SText "本文", SFill, SText "署名"]]
        shapes "[fill]中央[fill]\n" @?= [[SFill, SText "中央", SFill]]
        shapes "[fill]\n" @?= [[SFill]]
        diags "本文[fill]署名\n" @?= [],
      testCase "root ADR 0491: G02301 for [fill] with an argument, and nothing put" $ do
        diags "本文[fill 1zw]署名\n" @?= [("G02301", "fill は引数を取りません")]
        diags "本文[fill a=1]署名\n" @?= [("G02301", "fill は引数を取りません")]
        shapes "本文[fill 1zw]署名\n" @?= [[SText "本文署名"]],
      testCase "root ADR 0491: G02038 for [fill] with prose" $
        codes "[fill: 本文]\n" @?= ["G02038"],
      testCase "root ADR 0491: G02303 for [fill] in a ruby base, a reading, a warichu and a tcy; nothing put there" $ do
        diags "[ruby とうきょう: 東[fill]京]\n" @?= [("G02303", "ルビの親文字には fill を置けません")]
        shapes "[ruby とうきょう: 東[fill]京]\n" @?= [[SRuby [([SText "東京"], Just "とうきょう")]]]
        diags "[ruby [fill]: 東京]\n" @?= [("G02303", "ルビの読みには fill を置けません")]
        shapes "[ruby [fill]: 東京]\n" @?= [[SRuby [([SText "東京"], Just "")]]]
        diags "[warichu: 注[fill]記]\n" @?= [("G02303", "割注には fill を置けません")]
        shapes "[warichu: 注[fill]記]\n" @?= [[SWarichu "注記"]]
        diags "[tcy: A[fill]B]\n" @?= [("G02303", "縦中横には fill を置けません")]
        shapes "[tcy: A[fill]B]\n" @?= [[STcy "AB"]],
      testCase "root ADR 0491: every [fill] of a ruby base is reported" $
        codes "[ruby とうきょう: 東[fill]京[fill]]\n" @?= ["G02303", "G02303"],
      testCase "root ADR 0491: [distribute 5zw: 東京都] is a Distribute of 5 zw" $ do
        shapes "[distribute 5zw: 東京都]\n" @?= [[SDist (AkiZw 5) [SText "東京都"]]]
        assertBool "an absolute width" (case shapes "[distribute 10mm: 東京都]\n" of [[SDist (AkiAbs w) [SText "東京都"]]] -> w > 0; _ -> False)
        shapes "[distribute 4zw: [strong: 本]文]\n" @?= [[SDist (AkiZw 4) [SStyle "strong" [SText "本"], SText "文"]]]
        diags "[distribute 5zw: 東京都]\n" @?= [],
      testCase "root ADR 0491: G02302 for the width, the phrase put at its natural length" $ do
        diags "[distribute 0zw: 東京都]\n" @?= [("G02302", "幅は 0 より大きくします: 0zw" <> distributeHint)]
        diags "[distribute -1zw: 東京都]\n" @?= [("G02302", "幅は 0 より大きくします: -1zw" <> distributeHint)]
        diags "[distribute abc: 東京都]\n" @?= [("G02302", "幅を読めません: abc" <> distributeHint)]
        diags "[distribute: 東京都]\n" @?= [("G02302", "distribute には幅を一つ書きます" <> distributeHint)]
        diags "[distribute 5zw 6zw: 東京都]\n" @?= [("G02302", "distribute には幅を一つ書きます" <> distributeHint)]
        diags "[distribute w=5zw: 東京都]\n" @?= [("G02302", "distribute には幅を一つ書きます" <> distributeHint)]
        shapes "[distribute 0zw: 東京都]\n" @?= [[SText "東京都"]],
      testCase "root ADR 0491: G02302 for the phrase" $ do
        diags "a[distribute 5zw]b\n" @?= [("G02302", "distribute には語句を書きます" <> distributeHint)]
        diags "[distribute 5zw: ]\n" @?= [("G02302", "distribute には語句を書きます" <> distributeHint)]
        diags "[distribute 5zw: 東|京]\n" @?= [("G02302", "distribute には語句を書きます" <> distributeHint)]
        shapes "a[distribute 5zw]b\n" @?= [[SText "ab"]],
      testCase "root ADR 0491: G02303 for a fill and a distribute in the phrase" $ do
        diags "[distribute 5zw: 東[fill]京]\n" @?= [("G02303", "distribute の語句には fill を置けません")]
        shapes "[distribute 5zw: 東[fill]京]\n" @?= [[SDist (AkiZw 5) [SText "東京"]]]
        diags "[distribute 5zw: 東[distribute 2zw: 京]]\n" @?= [("G02303", "distribute の語句には distribute を置けません")]
        shapes "[distribute 5zw: 東[distribute 2zw: 京]]\n" @?= [[SDist (AkiZw 5) [SText "東京"]]]
        -- a line break written in a command is G02056 before the evaluation
        codes "[distribute 5zw: 東\\\n京]\n" @?= ["G02056"],
      testCase "root ADR 0491: G02303 for a distribute in a ruby base, a warichu and a tcy; the phrase put without it" $ do
        diags "[ruby とうきょう: [distribute 3zw: 東京]]\n" @?= [("G02303", "ルビの親文字には distribute を置けません")]
        shapes "[ruby とうきょう: [distribute 3zw: 東京]]\n" @?= [[SRuby [([SText "東京"], Just "とうきょう")]]]
        diags "[warichu: [distribute 3zw: 注記]]\n" @?= [("G02303", "割注には distribute を置けません")]
        shapes "[warichu: [distribute 3zw: 注記]]\n" @?= [[SWarichu "注記"]]
        diags "[tcy: [distribute 3zw: AB]]\n" @?= [("G02303", "縦中横には distribute を置けません")]
        diags "[ruby [distribute 3zw: とうきょう]: 東京]\n" @?= [("G02303", "ルビの読みには distribute を置けません")],
      testCase "fill and distribute are built-in commands a plugin may not override by name" $ do
        parseBuiltin "fill" @?= Just BFill
        parseBuiltin "distribute" @?= Just BDistribute
        isJust (pluginCommandName "fill") @?= False
        isJust (pluginCommandName "distribute") @?= False
    ]
