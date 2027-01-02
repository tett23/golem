-- | The schema of style.toml: its keys and their values (docs/adr ADR 0169, root ADR 0497).
module Golem.Project.Style.Schema
  ( styleSchema,
    charStyleNode,
    paraStyleNode,
    regexStyleNode,
    gradientFields,
  )
where

import Data.Text (Text)
import Golem.Project.Bibliography qualified as BibParser
import Golem.Project.Position qualified as P
import Golem.Project.Style.Read
import Golem.Project.Style.Types
import Golem.Project.TomlSchema
import Prelude hiding (fail)

{- | The keys of style.toml and their values (docs/adr ADR 0169), in the
order the decoder reads them. A key the decoder reads and the schema does
not have is unknown to 'parseStyle'; a key the schema has and the decoder
does not read is caught by the test of the schema.
-}
styleSchema :: Node
styleSchema =
  NTable
    [ ("values", NTable [("length", NNamed Nothing dim), ("aki", NNamed Nothing str), ("count", NNamed Nothing int)]),
      ("page", pageNode),
      ("fonts", NNamed (Just FontRoles) (NTable [("ja", str), ("latin", str), ("ipa", str), ("features", features), ("punctuation-proportional", bool), ("instance", str), ("axes", NNamed Nothing numberNode), ("generic-family", enum (map fst genericFamilyValues)), ("ja-license", str), ("latin-license", str), ("ipa-license", str), ("ja-sha256", str), ("latin-sha256", str), ("ja-version", str), ("latin-version", str), ("ja-embedding", fontEmbeddingNode), ("latin-embedding", fontEmbeddingNode), ("unicode-fonts", NArray (NTable [("match", NArray str), ("font", str), ("sha256", str), ("version", str)])), ("display-name", str)])),
      ("character-styles", NNamed (Just CharStyles) charStyleNode),
      ("paragraph-styles", NNamed (Just ParaStyles) paraStyleNode),
      ("bibliography", BibParser.bibliographySchema),
      ("separators", NNamed (Just Separators) separatorNode),
      ("headings", NNamed Nothing headingNode),
      ("composition", compositionNode),
      ("kinsoku-sets", NNamed (Just KinsokuSets) (NTable [(key, NArray str) | key <- ["start-add", "start-remove", "end-add", "end-remove"]])),
      ("numbers", NTable [("vertical", enum verticalValues), ("ref-page", enum refPageValues)]),
      ("emphasis", NRejected),
      ("notes", notesNode),
      -- the keys of [notes] for the endnotes; numbering = "page" is G03278, which completion leaves out (root ADR 0412)
      ( "endnotes",
        NTable
          [ ("numbering", enum (filter (/= "page") numberingValues)),
            ("mark-format", str),
            ("mark-style", ref CharStyles),
            ("body-mark-style", ref CharStyles),
            ("body-style", ref ParaStyles),
            ("heading-style", ref ParaStyles),
            ("mark-shape", enum markShapeValues)
          ]
      ),
      ("sidenotes", NTable [("side", enum sideValues), ("width", dim), ("gap", dim), ("font", NRejected), ("size", NRejected), ("marker", enum markerValues), ("marker-style", ref CharStyles)]),
      ("figures", NTable [("number", str), ("wrap-gap", dim), ("color", str), ("caption-position", enum figureCaptionPositionValues), ("caption-align", enum figureCaptionAlignValues), ("caption-gap", dim), ("number-style", str), ("title-style", str), ("align", enum figureCaptionAlignValues), ("space-before", NEither [int, dim]), ("space-after", NEither [int, dim])]),
      ("theorems", NNamed (Just ParaStyles) (NTable [("name", str), ("counter", str), ("numbered", bool), ("number", str), ("name-style", ref CharStyles), ("qed", bool)])),
      ("math", NTable [("number", str), ("macros", NNamed Nothing str)]),
      ("tikz", NTable [("styles", NNamed Nothing str)]),
      ("halftones", NNamed Nothing (NTable (("dpi", int) : [(k, plateNode) | (k, _) <- processInks]))),
      ("tables", NTable [("number", str), ("caption-position", enum captionPositionValues), ("table-style", ref TableStyles), ("keep-first-rows", int), ("keep-last-rows", int)]),
      ("plate", NArray (NTable [("name", str), ("role", enum printPlateRoles), ("cmyk", NArray int), ("maxUm", int), ("material", str)])),
      ("color", NTable [("intent", str), ("swatches", NNamed (Just Swatches) swatchNode)]),
      ("masters", NNamed (Just Masters) masterNode),
      -- the text frames (root ADR 0438)
      ("frames", NNamed (Just Frames) frameNode),
      -- where the text of a frame goes on (root ADR 0674)
      ("frame-links", NNamed Nothing (NTable [("next", ref Frames), ("page-offset", int)])),
      -- the line styles and the paths (root ADR 0525)
      ("line-styles", NNamed (Just LineStyles) lineStyleNode),
      ("paths", NNamed (Just Paths) pathNode),
      ("gradients", NNamed (Just Gradients) (NTable gradientFields)),
      -- the table styles (root ADR 0526)
      ("table-styles", NNamed (Just TableStyles) (NTable [(k, tableRuleNode) | k <- tableRuleKeys])),
      -- the outlines of figures (root ADR 0464)
      ("outlines", NNamed Nothing (NTable [("path", str)])),
      ("verse", NRejected),
      ("printings", NTable [("format", str)]),
      ("toc", NTable [("leader", enum leaderValues)]),
      ("lists", NTable [("bullets", NArray str), ("numbers", NArray str), ("gap", dim), ("marker-style", ref CharStyles)]),
      ("aki-sets", NNamed (Just AkiSets) akiSetNode),
      ("index", NTable [("columns", int), ("column-gap", dim), ("section-headings", bool)]),
      -- the named sets of columns (root ADR 0717)
      ("column-sets", NNamed Nothing (NTable [("columns", int), ("column-gap", dim)])),
      ("code", codeNode),
      -- the format of the galley alone (root ADR 0662)
      ("galley", NTable [("paper", enum (map fst pageSizes)), ("writing-mode", enum ["horizontal", "vertical"]), ("columns", int), ("font-size-pt", numberNode), ("line-height-pt", numberNode), ("margin-mm", NArray numberNode), ("redline-width-mm", numberNode), ("redline-gap-mm", numberNode)]),
      ("hidden-folio", NTable [("enabled", bool), ("pages", enum (map fst hiddenFolioPagesValues)), ("size", dim), ("gutter", dim), ("character-style", str)]),
      -- the quotation marks of [q] by primary language (root ADR 0631)
      ("quotes", NNamed Nothing (NArray str))
    ]
  where
    swatchNode = NTable [("cmyk", NArray int), ("plates", NNamed Nothing int), ("overprint-stroke", bool), ("overprint-fill", bool), ("overprint-mode", int)]
    plateNode = NTable [("lpi", int), ("angle", numberNode), ("origin", NArray str)]
    pageNode =
      NTable
        [ ("size", NEither [enum (map fst pageSizes), NTable [("width", dim), ("panels", NArray dim), ("height", dim)]]),
          ("binding", enum bindingValues),
          ("layout", enum ["single", "facing"]),
          ("writing-mode", enum writingModeValues),
          ("grid", gridNode),
          ("bleed", dim),
          -- root ADR 0797
          ("folds", NArray (NEither [enum ["panels"], dim, NTable [("x", dim), ("y", dim), ("pages", enum foldPagesValues)]])),
          ("fold-marks", NEither [enum foldLineValues, NTable [("line", enum foldLineValues), ("length", dim), ("weight", dim)]]),
          -- root ADR 0843
          ("die", NTable [("corner-radius", dim), ("corners", enum ["fore-edge", "all"]), ("outline", str), ("windows", NArray str)])
        ]
    gridNode =
      NTable
        [ ("font-size", dim),
          ("character-advance", dim),
          ("characters", int),
          ("lines", int),
          ("line-pitch", dim),
          ("alignment", enum ["grid", "free"]),
          ("columns", int),
          ("column-gap", dim),
          ("position", NTable [("top", dim), ("gutter", dim), ("left", dim), ("right", dim)])
        ]
    headingNode =
      NTable
        ( [ ("paragraph-style", ref ParaStyles),
            ("font", ref FontRoles),
            ("size", dim),
            ("number", str),
            ("number-title-separator", str),
            ("title-format", str),
            ("page-break", enum pageBreakValues),
            ("block-align", enum (map fst headingBlockAlignValues)),
            ("lines", int),
            -- retired (golem-driver ADR 0014): G03019
            ("running-head", NRejected),
            ("rule-before", ruleOrFalseNode),
            ("rule-after", ruleOrFalseNode)
          ]
            -- the box (root ADR 0720)
            <> boxNodes
        )
    compositionNode =
      NTable
        [ ("keep-parts", enum keepPartsValues),
          ("kinsoku", enum kinsokuValues),
          ("nested-kagi", enum nestedKagiValues),
          ("balance-columns", bool),
          ("page-breaking", enum pageBreakingValues),
          ("page-shortfall", int),
          ("figure-distance-weight", int),
          ("balance-spreads", bool),
          ("spread-mismatch-weight", int),
          ("kinsoku-set", kinsokuChoiceNode),
          ("hanging-punctuation", bool),
          ( "ruby",
            NTable
              [ ("mono-align", enum monoAlignValues),
                ("group-align", enum groupAlignValues),
                ("base-spacing", enum baseSpacingValues),
                ("overhang", dim),
                ("overhang-onto", enum overhangOntoValues),
                ("reading-style", ref CharStyles),
                ("adjacent", enum rubyAdjacentValues),
                ("base-tracking", int)
              ]
          ),
          ("tate-chu-yoko", NTable [("tracking", int)]),
          ("kenten", enum kentenShapeNames),
          ("pretolerance", int),
          ("tolerance", int),
          ("emergency-stretch", dim),
          ("protrusion", bool),
          ("expansion", NTable [("limit", int), ("step", int)]),
          ("explicit-hyphen-penalty", int),
          ("number-unit-penalty", int),
          -- the tags and the words are checked by hyphenationExceptionChecks (docs/adr ADR 0272)
          ("hyphenation-exceptions", NNamed Nothing (NArray str))
        ]
    notesNode =
      NTable
        [ ("placement", enum placementValues),
          ("numbering", enum numberingValues),
          -- the place of a rule in its column is for paragraphs and headings (golem-driver ADR 0027)
          ("rule", NTable ([kv | kv@(k, _) <- ruleKeys, k `notElem` columnKeys] <> [(k, NRejected) | k <- columnKeys])),
          ("mark-size", dim),
          ("mark-format", str),
          ("mark-style", ref CharStyles),
          ("body-mark-style", ref CharStyles),
          ("body-style", ref ParaStyles),
          ("heading-style", ref ParaStyles),
          ("footnote", NTable [("body-style", ref ParaStyles)]),
          ("chapter-end", NTable [("body-style", ref ParaStyles), ("heading-style", ref ParaStyles)]),
          ("mark-shape", enum markShapeValues)
        ]
    columnKeys = ["start-indent", "end-indent", "keep-in-column"]
    masterNode =
      NTable
        [ ( "running-head",
            NTable [("position", enum masterPositions), ("content", runningContent), ("even", runningContent), ("odd", runningContent), ("character-style", ref CharStyles)]
          ),
          ("folio", NTable [("position", enum masterPositions), ("content", str), ("format", str), ("character-style", ref CharStyles)]),
          ("frames", NArray (ref Frames)),
          ("paths", NArray (ref Paths)),
          -- the parent and the master frame (root ADR 0530)
          ("based-on", ref Masters),
          ("body-frame", ref Frames)
        ]
    -- a text frame (root ADR 0438)
    frameNode =
      NTable
        [ ("position-anchor", NTable [("path", ref Paths), ("point", str)]),
          ("x", dim),
          ("y", dim),
          ("y-baseline", dim),
          ("width", dim),
          ("height", dim),
          ("unit", enum ["mm", "pt", "Q"]),
          ("path", str),
          ("x-from", enum ["left", "inside", "outside"]),
          ("paragraph-style", ref ParaStyles),
          ("writing-mode", enum writingModeValues),
          ("wrap", enum ["none", "around"]),
          -- the gap around a frame of wrap around (root ADR 0625)
          ("wrap-gap", dim),
          ("text", str),
          -- one string for both pages, or one for each (root ADR 0809)
          ("markup", NEither [str, NTable [("even", str), ("odd", str)]]),
          ("line-style", ref LineStyles),
          -- the image of a frame a master page puts, and how it is fitted (root ADR 0527)
          ("image", str),
          ("alt", str),
          ("fit", enum (map fst frameFitNames)),
          ("fit-anchor", enum (map fst fitAnchorNames))
        ]
    -- a line style: the keys of a rule spec that draw the line (root ADR 0525)
    -- a rule of a table style: false, the name of a line style, or a line style (root ADR 0526)
    tableRuleNode = NEither [NValue LFalse, ref LineStyles, lineStyleNode]
    lineStyleNode =
      NTable
        [ ("weight", dim),
          ("color", ref Swatches),
          ("style", enum (map fst ruleStyleNames)),
          ("dash", dim),
          ("gap", dim)
        ]
    -- a path (root ADR 0525)
    pathNode =
      NTable
        [ ("path", str),
          ("unit", enum ["mm", "pt", "Q"]),
          ("x-from", enum ["left", "inside", "outside"]),
          ("line-style", ref LineStyles),
          ("fill", str),
          ("anchors", NNamed Nothing (NEither [NArray int, anchorNode]))
        ]
    anchorNode = NTable [("at", NArray int), ("incoming", NArray numberNode), ("outgoing", NArray numberNode)]
    runningContent = NEither [str, NArray str]
    akiSetNode =
      NTable
        [ ("based-on", ref AkiSets),
          ( "rules",
            NArray
              ( NTable
                  [ ("before", classes (akiClassNames <> ["line-start", "paragraph-start"])),
                    ("after", classes (akiClassNames <> ["line-end"])),
                    ("optimum", str),
                    ("minimum", str),
                    ("maximum", str)
                  ]
              )
          )
        ]
    classes cs = NEither [enum cs, NArray (enum cs)]
    codeNode =
      NTable
        [ ("number", str),
          ("line-numbers", bool),
          ("line-number-color", ref Swatches),
          ("highlight", ref Swatches),
          ("added", ref Swatches),
          ("removed", ref Swatches),
          ("wrap-mark", str),
          ("continued", str),
          ("plain-languages", NArray str),
          -- the paths of the grammars are checked by the decoder and read later (root ADR 0873)
          ("grammars", NNamed Nothing str),
          -- the kinds are checked by the decoder, with its own message (golem-driver ADR 0023)
          ("colors", NNamed Nothing (ref Swatches))
        ]

-- | The settings shared by [gradients.<name>] and @style-def gradient.
gradientFields :: [(Text, Node)]
gradientFields =
  [ ("kind", enum ["linear", "radial"]),
    ("from", NArray str),
    ("to", NArray str),
    ("center", NArray str),
    ("radius", dim),
    ("stops", NArray (NTable [("at", numberNode), ("color", ref Swatches)]))
  ]

-- | [character-styles.<name>].
charStyleNode :: Node
charStyleNode =
  NTable
    ( [ ("based-on", ref CharStyles),
        ("font", ref FontRoles),
        ("size", dim),
        ("color", ref Swatches),
        ("synthetic-bold", bool),
        ("synthetic-italic", bool)
      ]
        <> featureNodes
        <> [ ("background", NEither [ref Swatches, NValue LFalse]),
             ("padding", dim),
             ("wrap-mark", str),
             ("no-break", bool),
             ("features", features),
             ("position", enum (map fst P.positionValues)),
             ("underline", decorationNode),
             ("strikethrough", decorationNode),
             -- the box of a regex style (root ADR 0661)
             ("box", enum (map fst charBoxValues)),
             ("inner-tracking", int),
             ("box-width", numberNode)
           ]
    )

-- | An underline or a strikethrough: true, false or a table (docs/adr/0270).
decorationNode :: Node
decorationNode =
  NEither
    [ bool,
      NTable
        [ ("weight", dim),
          ("offset", dim),
          ("side", enum ["left", "right"]),
          ("style", enum (map fst ruleStyleNames)),
          ("dash", dim),
          ("gap", dim),
          ("color", ref Swatches)
        ]
    ]

kinsokuChoiceNode :: Node
kinsokuChoiceNode = NEither [enum ["none"], ref KinsokuSets]

-- | [paragraph-styles.<name>].
paraStyleNode :: Node
paraStyleNode =
  NTable
    ( [ ("based-on", ref ParaStyles),
        ("font", ref FontRoles),
        ("size", dim),
        ("line-breaks", enum lineBreaksValues),
        ("line-number-interval", int),
        ("line-pitch", NEither [enum ["auto"], dim]),
        ("space-between", NEither [int, dim]),
        ("number-title-separator", str),
        ("title-format", str),
        ("space-before", NEither [int, dim]),
        ("space-after", NEither [int, dim]),
        ("align", enum alignValues),
        ("indent", dim),
        ("first-line-indent", dim),
        ("end-indent", dim),
        ("regex-styles", NArray regexStyleNode),
        ("aki-set", ref AkiSets),
        ("kinsoku-set", kinsokuChoiceNode),
        ("keep-with-next", int),
        ("keep-all-lines", bool),
        ("keep-first-lines", int),
        ("keep-last-lines", int),
        ("page-break", enum paraStartValues),
        ("line-adjustment", enum lineAdjustmentValues),
        ("stretch-limit", int),
        ("shrink-order", adjustOrderNode),
        ("stretch-order", adjustOrderNode),
        ("next-style", ref ParaStyles),
        ("initial-style", ref CharStyles),
        ("opening-indent", enum openingIndentValues),
        ("drop-lines", int),
        ("drop-gap", dim),
        ("fit-characters", int)
      ]
        <> featureNodes
        <> boxNodes
        <> [ ("rule-before", ruleOrFalseNode),
             ("rule-after", ruleOrFalseNode),
             ("features", features)
           ]
    )

-- | shrink-order and stretch-order (docs/adr/0278): an array of names and arrays of names.
adjustOrderNode :: Node
adjustOrderNode = NArray (NEither [enum adjustPlaceNames, NArray (enum adjustPlaceNames)])

-- | One regex style of a paragraph style (docs/adr ADR 0015).
regexStyleNode :: Node
regexStyleNode = NTable [("pattern", str), ("style", ref CharStyles), ("box", enum (map fst charBoxValues)), ("box-width", numberNode)]

-- | The keys of one named separator (root ADR 0398).
separatorNode :: Node
separatorNode =
  NTable
    [ ("kind", enum ["blank", "rule", "text"]),
      ("lines", int),
      ("space-before", int),
      ("space-after", int),
      ("text", str),
      ("character-style", ref CharStyles),
      ("align", enum ["start", "center", "end"]),
      ("rule", NTable [kv | kv@(k, _) <- ruleKeys, k `elem` ["length", "weight", "color", "style", "dash", "gap"]]),
      ("function", str),
      ("command", str)
    ]

-- | The keys of 'boxKeysOf': the box of a paragraph style (docs/adr/0271) or a heading (root ADR 0720).
boxNodes :: [(Text, Node)]
boxNodes =
  [ ("background", NEither [ref Swatches, NValue LFalse]),
    ("padding", dim),
    ("border", NEither [ref Swatches, NValue LFalse]),
    ("border-width", dim),
    ("border-style", enum ["solid", "dashed", "dotted"]),
    ("border-radius", dim),
    ("border-sides", NArray (enum boxSideValues))
  ]

-- | The keys of 'featureKeysOf'.
featureNodes :: [(Text, Node)]
featureNodes = zip featureKeys [enum (map fst kerningValues), int, bool, dim, enum (map fst punctuationWidthValues)]

-- | A rule spec, or false (golem-driver ADR 0027).
ruleOrFalseNode :: Node
ruleOrFalseNode = NEither [NValue LFalse, NTable ruleKeys]

-- | The keys of a rule spec (golem-driver ADR 0024, 0027, 0028).
ruleKeys :: [(Text, Node)]
ruleKeys =
  [ ("length", dim),
    ("weight", dim),
    ("space-before", dim),
    ("space-after", dim),
    ("color", ref Swatches),
    ("style", enum (map fst ruleStyleNames)),
    ("dash", dim),
    ("gap", dim),
    ("start-indent", dim),
    ("end-indent", dim),
    ("keep-in-column", bool)
  ]

-- | The OpenType features of a role or a style (docs/adr/0268).
features :: Node
features = NArray str

str, dim, int, bool :: Node
str = NValue LString
dim = NValue LDimension
int = NValue LInteger
bool = NValue LBoolean

-- | a finite number, integer or not (the coordinates of axes, Golem ADR 0358)
numberNode :: Node
numberNode = NValue LNumber

fontEmbeddingNode :: Node
fontEmbeddingNode =
  NTable
    [ ("allow", NArray (enum fontEmbeddingTargets)),
      ("fallback", NTable [(target, NArray (ref FontRoles)) | target <- fontEmbeddingTargets])
    ]

enum :: [Text] -> Node
enum = NValue . LEnum

ref :: Namespace -> Node
ref = NValue . LRef
