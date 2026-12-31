{- | The schema of style.toml (docs/adr ADR 0169): every key of the schema
is one the decoder reads, the unknown keys keep their messages, codes and
positions, an error of a value does not hide an unknown key, and the keys
of @style-def come from the schema. An unknown key in any table and a
value outside any enumeration are not read silently (root ADR 0743 I1).
-}
module StyleSchemaSpec (tests) where

import Data.ByteString qualified as BS
import Data.List (isPrefixOf)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Local (charStyleKeys, gradientStyleKeys, paraStyleKeys, regexStyleKeys)
import Golem.Project.Style.Read (lineBreaksValues)
import Golem.Project.Style.Schema (styleSchema)
import Golem.Project.Style.Types (Style (..))
import Golem.Project.TomlSchema
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit
import Toml.Schema (FromValue (..), MatchMessage (..), Matcher, Result (..), Value, Value' (..), runMatcher, table)
import Toml.Syntax (Position (..))

-- | A step of a path of the schema: a key, a name of a named table, an element of an array.
data Step = SKey Text | SName | SIndex
  deriving stock (Show)

-- | Every key of a schema, with the path to it and its node.
keyPaths :: Node -> [([Step], Node)]
keyPaths = go []
  where
    go pre = \case
      NTable kvs -> concat [(pre <> [SKey k], n) : go (pre <> [SKey k]) n | (k, n) <- kvs]
      NNamed _ n -> go (pre <> [SName]) n
      NArray n -> go (pre <> [SIndex]) n
      NEither ns -> concatMap (go pre) ns
      _ -> []

-- | A TOML document with the value at the path, and the keys each table along it requires.
docWith :: [Step] -> Value -> Value
docWith steps leaf = go [] steps
  where
    go here = \case
      [] -> leaf
      SKey k : rest ->
        let extras = case (here, k, leaf) of
              (["separators", _], "kind", Text' _ "blank") -> [("lines", Integer 1)]
              (["separators", _], "kind", Text' _ "text") -> [("text", Text "x")]
              (["separators", _], "kind", Text' _ "rule") -> []
              (["gradients", _], "kind", Text' _ "radial") -> required here "center"
              (["plate", "[]"], "role", Text' _ "height") -> ("maxUm", Integer 150) : required here k
              _ -> requiredFor here k
         in Table (table ((k, go (here <> [k]) rest) : [kv | kv@(k', _) <- extras, k' /= k]))
      SName : rest ->
        let n = if here == ["headings"] then "1" else "x"
         in Table (table [(n, go (here <> [n]) rest)])
      SIndex : rest -> List (go (here <> ["[]"]) rest : arraySiblings here)
    -- Physical anchors are meaningful only without a gutter in single mode.
    physical = keysOf steps `elem` [["page", "grid", "position", "left"], ["page", "grid", "position", "right"]]
    -- the panels of a page too (root ADR 0797)
    panels = take 3 (keysOf steps) == ["page", "size", "panels"]
    requiredFor here k
      | null here && plateSwatch = [("plate", List [Table (table (required ["plate", "[]"] ""))])]
      | (physical || panels) && here == ["page"] = ("layout", Text "single") : required here k
      | physical && here == ["page", "grid", "position"] = [("top", Text "10mm")]
      | otherwise = required here k
    plateSwatch = case keysOf steps of
      "color" : "swatches" : _ : "plates" : _ -> True
      _ -> False
    arraySiblings ["halftones", _, _, "origin"] = [Text "0pt"]
    -- the four margins of the galley (root ADR 0662)
    arraySiblings ["galley", "margin-mm"] = replicate 3 (Integer 20)
    arraySiblings ["gradients", _, key] | key `elem` ["from", "to", "center"] = [Text "0pt"]
    arraySiblings ["gradients", _, "stops"] = [stop 1]
    arraySiblings here = replicate (fromMaybe 1 (bibliographyArrayLength here) - 1) (Text "x")

-- | The keys a table at a path needs besides the key written there.
required :: [Text] -> Text -> [(Text, Value)]
required here k = case here of
  ["page"] -> [("size", Text "B6")]
  ["page", "size"] -> [("width", Text "100mm") | k /= "panels"] <> [("height", Text "100mm")]
  ["page", "folds", "[]"] -> [("x", Text "1mm") | k /= "y"]
  ["page", "grid"] ->
    [ ("font-size", Text "10pt"),
      ("characters", Integer 40),
      ("lines", Integer 30),
      ("line-pitch", Text "16pt"),
      ("position", Table (table [("top", Text "10mm"), ("gutter", Text "10mm")]))
    ]
  ["page", "grid", "position"] -> [("top", Text "10mm"), ("gutter", Text "10mm")]
  ["aki-sets", _, "rules", _] -> [("before", Text "opening"), ("after", Text "closing"), ("optimum", Text "四分")]
  ["paragraph-styles", _, "regex-styles", _] -> [("pattern", Text "x"), ("style", Text "bold")]
  ["fonts", _, "unicode-fonts", "[]"] -> [("match", List [Text "gc=P"]), ("font", Text "punctuation.otf")]
  ["fonts", _, side] | side `elem` ["ja-embedding", "latin-embedding"] -> [("allow", List [Text "pdf"])]
  ["composition", "expansion"] -> [("limit", Integer 1), ("step", Integer 1)]
  ["sidenotes"] -> [("width", Text "10mm"), ("gap", Text "1mm")]
  ["masters", _, "running-head"] ->
    ("position", Text "top-outside") : case k of
      "even" -> [("odd", Text "title")]
      "odd" -> [("even", Text "title")]
      "content" -> []
      _ -> [("content", Text "title")]
  ["masters", _, "folio"] -> [("position", Text "bottom-center")]
  ["frames", _, "markup"] -> [("even", Text "x") | k /= "even"] <> [("odd", Text "x") | k /= "odd"]
  ["frames", _, "position-anchor"] -> [("path", Text "guide"), ("point", Text "start")]
  ["paths", _, "anchors", _] -> [("at", List [Integer 1, Integer 1])]
  ["plate", "[]"] ->
    [("name", Text "x"), ("role", Text (if k == "maxUm" then "height" else "spot")), ("cmyk", cmyk)]
  ["color", "swatches", _] -> [("cmyk", cmyk) | k /= "plates"]
  ["halftones", _] -> [("dpi", Integer 300)]
  ["halftones", _, _] -> [("lpi", Integer 30), ("angle", Integer 0)]
  ["gradients", _] ->
    [("stops", List [stop 0, stop 1])]
      <> if k `elem` ["center", "radius"]
        then [("kind", Text "radial"), ("center", point "0pt"), ("radius", Text "1pt")]
        else [("kind", Text "linear"), ("from", point "0pt"), ("to", point "1pt")]
  ["gradients", _, "stops", "[]"] -> [("at", Integer 0), ("color", Text "x")]
  -- a die has a shape, and its corners a radius (root ADR 0843)
  ["page", "die"] | k `notElem` ["corner-radius", "outline", "windows"] -> [("corner-radius", Text "1mm")]
  ["separators", _] -> case k of
    "kind" -> [("lines", Integer 1)]
    "lines" -> [("kind", Text "blank")]
    "text" -> [("kind", Text "text")]
    "character-style" -> [("kind", Text "text"), ("text", Text "x")]
    "function" -> [("command", Text "separator")]
    "command" -> [("function", Text "separator.emet")]
    _ -> [("kind", Text "rule")]
  ["separators", _, "rule"] -> dashed
  ["notes", "rule"] -> ("length", Text "10mm") : dashed
  ["line-styles", _] -> dashed
  -- a rule of a table style written as a line style (root ADR 0526)
  ["table-styles", _, _] -> dashed
  _ | take 1 (reverse here) `elem` [["rule-before"], ["rule-after"], ["underline"], ["strikethrough"]] -> dashed
  _ -> []
  where
    -- a dash or a gap is for the styles of dashes and dots (golem-driver ADR 0028)
    dashed = [("style", Text "dashed") | k `elem` ["dash", "gap"]]

point :: Text -> Value
point x = List [Text x, Text "0pt"]

stop :: Integer -> Value
stop offset = Table (table [("at", Integer offset), ("color", Text "x")])

cmyk :: Value
cmyk = List [Integer 0, Integer 0, Integer 0, Integer 0]

-- | A value the decoder reads for the node at the path.
sample :: [Text] -> Node -> Value
sample here node = case (reverse here, node) of
  (_, NArray _) | Just count <- bibliographyArrayLength here -> List (replicate count (Text "x"))
  (k : _, _) | k `elem` ["content", "even", "odd"], "running-head" `elem` here -> Text "title"
  ("cmyk" : _, _) -> cmyk
  (["margin-mm", "galley"], _) -> List (replicate 4 (Integer 20))
  (["plates", _, "swatches", "color"], _) -> Table (table [("x", Integer 1)])
  (["dpi", _, "halftones"], _) -> Integer 300
  (["origin", _, _, "halftones"], _) -> List [Text "0pt", Text "0pt"]
  (["[]", "origin", _, _, "halftones"], _) -> Text "0pt"
  (["fill", _, "paths"], _) -> Text "gradient:x"
  (["stops", _, "gradients"], _) -> List [stop 0, stop 1]
  (["radius", _, "gradients"], _) -> Text "1pt"
  (["to", _, "gradients"], _) -> point "1pt"
  (["[]", "to", _, "gradients"], _) -> Text "1pt"
  ([k, _, "gradients"], _) | k `elem` ["from", "center"] -> point "0pt"
  (["[]", k, _, "gradients"], _) | k `elem` ["from", "center"] -> Text "0pt"
  (["at", "[]", "stops", _, "gradients"], _) -> Integer 0
  (k : "[]" : "rules" : _, _) | k `elem` ["optimum", "minimum", "maximum"] -> Text "四分"
  ("function" : _ : "separators" : _, _) -> Text "separator.emet"
  ("mark-format" : _, _) -> Text "{n}"
  ("numbers" : "lists" : _, _) -> List [Text "{n}"]
  -- an OpenType feature (docs/adr/0268)
  ("features" : _, _) -> List [Text "smcp"]
  ("match" : "[]" : "unicode-fonts" : _, _) -> List [Text "gc=P"]
  -- pinned SHA-256 digests (root ADR 0718)
  (k : _, _) | k `elem` ["ja-sha256", "latin-sha256", "sha256"] -> Text (T.replicate 64 "0")
  -- the path data of a text frame (root ADR 0438)
  ("path" : _ : "frames" : _, _) -> Text "M 0 0 L 1 0 L 1 1 Z"
  -- the path data of a path (root ADR 0525)
  ("path" : _ : "paths" : _, _) -> Text "M 0 0 L 1 0"
  (k : _ : "anchors" : _ : "paths" : _, NArray _) | k `elem` ["at", "incoming", "outgoing"] -> List [Integer 1, Integer 1]
  _ -> case node of
    NValue l -> leafSample l
    NTable _ -> Table (table (required here ""))
    NNamed _ _ -> Table (table [])
    NArray (NValue l) -> List [leafSample l]
    NArray _ -> List []
    NEither (n : _) -> sample here n
    _ -> Text "x"
  where
    leafSample = \case
      LString -> Text "x"
      LDimension -> Text "1pt"
      LInteger -> Integer 1
      LNumber -> Double 1.5
      LBoolean -> Bool False
      LFalse -> Bool False
      LEnum (v : _) -> Text v
      LEnum [] -> Text "x"
      LRef _ -> Text "x"

-- | The bibliography schema has arrays with fixed cardinalities.
bibliographyArrayLength :: [Text] -> Maybe Int
bibliographyArrayLength here
  | take 1 here /= ["bibliography"] = Nothing
  | take 1 (reverse here) == ["months"] = Just 12
  | "locator-labels" `elem` here, take 1 (reverse here) /= ["locator-labels"] = Just 2
  | take 3 (reverse here) == ["label", "editor", "names"] = Just 2
  | otherwise = Nothing

-- | The path of keys of the steps, with the names of 'docWith'.
keysOf :: [Step] -> [Text]
keysOf = go []
  where
    go here = \case
      [] -> here
      SKey k : rest -> go (here <> [k]) rest
      SName : rest -> go (here <> [if here == ["headings"] then "1" else "x"]) rest
      SIndex : rest -> go (here <> ["[]"]) rest

-- | The values of the enumerations of a node.
enumValues :: Node -> [Value]
enumValues = \case
  NValue (LEnum vs) -> map Text vs
  NEither ns -> concatMap enumValues ns
  NArray n -> [List [v] | v <- enumValues n]
  _ -> []

-- | The path of every table of a schema, the root first (root ADR 0743 I1).
tablePaths :: Node -> [[Step]]
tablePaths = go []
  where
    go pre = \case
      NTable kvs -> pre : concat [go (pre <> [SKey k]) n | (k, n) <- kvs]
      NNamed _ n -> go (pre <> [SName]) n
      NArray n -> go (pre <> [SIndex]) n
      NEither ns -> concatMap (go pre) ns
      _ -> []

-- | A key no table of the schema has.
unknownKey :: Text
unknownKey = "golem-adr-0743-unknown"

{- | Whether reading a document reports an unknown key, as parseStyle reads
it: the keys the schema does not know, and the keys the decoder leaves.
-}
reportsUnknown :: Value -> Bool
reportsUnknown v = bySchema || byDecoder
  where
    bySchema = case v of
      Table t -> not (null (unknownKeys styleSchema (Position 0 1 1 <$ t)))
      _ -> False
    byDecoder = case decodeStyle v of
      Failure es -> any unexpected es
      Success ws _ -> any unexpected ws

decodeStyle :: Value -> Result (MatchMessage ()) Style
decodeStyle v = runMatcher (fromValue v :: Matcher () Style)

unexpected :: MatchMessage () -> Bool
unexpected = isPrefixOf "unexpected key: " . matchMessage

-- | The code, message, line and column (from 1) of each diagnostic.
located :: Text -> [Diagnostic] -> [(Text, Text, Int, Int)]
located src ds =
  [ (c, diagMessage d, lcLine lc + 1, lcColumn lc + 1)
  | d <- ds,
    let DiagnosticCode c = diagCode d
        lc = offsetToLineCol (mkLineIndex src) (spanStart (diagSpan d))
  ]

errorsOf :: Text -> [(Text, Text, Int, Int)]
errorsOf src = either (located src) (const []) (parseStyle (FileId 0) src)

tests :: TestTree
tests =
  testGroup
    "the schema of style.toml (docs/adr ADR 0169)"
    [ testCase "every key of the schema is read by the decoder" $ do
        let paths = keyPaths styleSchema
        assertBool "the schema has keys" (length paths > 100)
        mapM_
          ( \(steps, node) -> do
              let here = keysOf steps
              case node of
                NRejected -> case decodeStyle (docWith steps (Text "x")) of
                  Failure es -> assertBool (show (here, es)) (not (any unexpected es))
                  Success ws _ -> assertFailure ("a rejected key is accepted: " <> show (here, ws))
                _ -> case decodeStyle (docWith steps (sample here node)) of
                  Success ws _ -> assertBool (show (here, ws)) (not (any unexpected ws))
                  Failure es -> assertFailure ("the sample does not read: " <> show (here, es))
          )
          [(steps, node) | (steps, node) <- paths, take 1 (keysOf steps) /= ["values"]],
      testCase "ADR 0346 I1: values are read before the style decoder" $
        errorsOf "[values.length]\nindent = \"1zw\"\n[paragraph-styles.quote]\nindent = \"indent\"\n" @?= [],
      testCase "every value of an enumeration is read at its key" $
        mapM_
          ( \(steps, node) ->
              mapM_
                ( \v -> case decodeStyle (docWith steps v) of
                    Success [] _ -> pure ()
                    r -> assertFailure (show (keysOf steps, v, r))
                )
                (enumValues node)
          )
          (keyPaths styleSchema),
      testCase "root ADR 0547 I2: an unknown key of [page]: G03136 at the key" $
        errorsOf "[page]\nsize = \"B6\"\nunknown = 1\n" @?= [("G03136", "知らないキーです: page.unknown", 3, 1)],
      testCase "root ADR 0547 I2: an unknown key of a paragraph style: G03136 at the key" $
        errorsOf "[paragraph-styles.body]\ncolour = \"x\"\n" @?= [("G03136", "知らないキーです: paragraph-styles.body.colour", 2, 1)],
      testCase "root ADR 0547 I2: an unknown key of [page.size]: G03136 at the key" $
        errorsOf "[page.size]\nwidth = \"100mm\"\nheight = \"100mm\"\ndepth = \"1mm\"\n" @?= [("G03136", "知らないキーです: page.size.depth", 4, 1)],
      testCase "root ADR 0547 I2: an unknown key of a regex style: G03136 with the index in the path" $
        errorsOf "[paragraph-styles.body]\nregex-styles = [{ pattern = \"x\", style = \"bold\", colour = 1 }]\n"
          @?= [("G03136", "知らないキーです: paragraph-styles.body.regex-styles[0].colour", 2, 50)],
      testCase "an error of a value and an unknown key are both reported, in the order of their positions" $
        errorsOf "[page]\nsize = \"B6\"\nbleed = \"1zw\"\nunknown = 1\n"
          @?= [ ("G03006", "塗り足しには zw を使えません (page.bleed)", 3, 9),
                ("G03136", "知らないキーです: page.unknown", 4, 1)
              ],
      testCase "an unknown key before an error of a value comes first" $
        errorsOf "[page]\nunknown = 1\nsize = \"B6\"\nbleed = \"1zw\"\n"
          @?= [ ("G03136", "知らないキーです: page.unknown", 2, 1),
                ("G03006", "塗り足しには zw を使えません (page.bleed)", 4, 9)
              ],
      testCase "a value outside an enumeration keeps its message" $
        errorsOf "[paragraph-styles.body]\nline-breaks = \"x\"\n"
          @?= [("G03006", "line-breaks に使えない値です: x（join, keep のどれか） (paragraph-styles.body.line-breaks)", 2, 15)],
      testCase "a kerning outside its values keeps its message and code" $
        errorsOf "[character-styles.em]\nkerning = \"x\"\n"
          @?= [("G03021", "kerning の値が正しくありません: x (character-styles.em.kerning)", 2, 11)],
      testCase "the keys of @style-def are those of the schema, in its order" $ do
        charStyleKeys @?= ["based-on", "font", "size", "color", "synthetic-bold", "synthetic-italic", "kerning", "tracking", "proportional-metrics", "baseline-shift", "punctuation-width", "background", "padding", "wrap-mark", "no-break", "position", "box", "inner-tracking", "box-width", "features", "underline", "strikethrough"]
        paraStyleKeys @?= ["based-on", "font", "size", "line-breaks", "line-number-interval", "line-pitch", "space-between", "number-title-separator", "title-format", "space-before", "space-after", "align", "indent", "first-line-indent", "end-indent", "aki-set", "kinsoku-set", "keep-with-next", "keep-all-lines", "keep-first-lines", "keep-last-lines", "page-break", "line-adjustment", "stretch-limit", "next-style", "initial-style", "opening-indent", "drop-lines", "drop-gap", "fit-characters", "kerning", "tracking", "proportional-metrics", "baseline-shift", "punctuation-width", "background", "padding", "border", "border-width", "border-style", "border-radius", "features", "border-sides", "shrink-order", "stretch-order"]
        regexStyleKeys @?= ["pattern", "style", "box", "box-width"]
        gradientStyleKeys @?= ["kind", "from", "to", "center", "radius", "stops"],
      testCase "root ADR 0743 I1: an unknown key in any table of the schema is reported" $ do
        let paths = [steps | steps <- tablePaths styleSchema, take 1 (keysOf steps) /= ["values"]]
        assertBool "the schema has tables" (length paths > 50)
        mapM_
          ( \steps ->
              assertBool (show (keysOf steps)) (reportsUnknown (docWith (steps <> [SKey unknownKey]) (Integer 1)))
          )
          paths,
      testCase "root ADR 0743 I1: a value outside an enumeration is not read silently at any key" $ do
        let enums = [steps | (steps, NValue (LEnum (_ : _))) <- keyPaths styleSchema, take 1 (keysOf steps) /= ["values"]]
        assertBool "the schema has enumerations" (length enums > 10)
        mapM_
          ( \steps -> case decodeStyle (docWith steps (Text "golem-adr-0743-none")) of
              Success [] _ -> assertFailure ("read silently: " <> show (keysOf steps))
              _ -> pure ()
          )
          enums,
      testCase "the values of line-breaks are those the decoder reads" $
        lineBreaksValues @?= ["join", "keep"],
      testCase "the byte offsets of the positions are in UTF-8" $
        let src = "# 日本語\n[page]\nsize = \"B6\"\nunknown = 1\n"
         in case parseStyle (FileId 0) src of
              Left [d] -> spanStart (diagSpan d) @?= BS.length (TE.encodeUtf8 (fst (T.breakOn "unknown" src)))
              r -> assertFailure (show r)
    ]
