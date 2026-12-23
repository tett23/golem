{- | PROTOTYPE (proto-math branch): the symbol table of the TeX math
subset. The classes are TeX's (TeXbook chapter 17, from memory; not
checked against the source of plain.tex or unicode-math). The characters
are those of unicode-math as remembered.
-}
module Golem.Math.Symbols
  ( AtomClass (..),
    symbolOf,
    charClass,
    bigOperator,
    bigOperatorChar,
    BigOp (..),
    operatorName,
    operatorLimits,
    spaceOf,
    accentOf,
    delimiterOf,
    Variant (..),
    variantOf,
    styleChar,
  )
where

import Data.Char (chr, isAsciiLower, isAsciiUpper, isDigit, ord)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Text (Text)

data AtomClass = Ord | Op | Bin | Rel | Open | Close | Punct | Inner
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | A control sequence that stands for one character, and its class.
symbolOf :: Text -> Maybe (Char, AtomClass)
symbolOf name = Map.lookup name symbols

symbols :: Map Text (Char, AtomClass)
symbols =
  Map.fromList $
    [(n, (c, Ord)) | (n, c) <- greek]
      <> [(n, (c, Bin)) | (n, c) <- bins]
      <> [(n, (c, Rel)) | (n, c) <- rels]
      <> [(n, (c, Ord)) | (n, c) <- ords]
      <> [(n, (c, Open)) | (n, c) <- opens]
      <> [(n, (c, Close)) | (n, c) <- closes]
      <> [("colon", (':', Punct)), ("ldotp", ('.', Punct)), ("cdotp", ('\x22C5', Punct)), ("cdots", ('\x22EF', Inner)), ("ldots", ('\x2026', Inner)), ("dots", ('\x2026', Inner))]
  where
    greek =
      [ ("alpha", 'α'),
        ("beta", 'β'),
        ("gamma", 'γ'),
        ("delta", 'δ'),
        ("epsilon", 'ϵ'),
        ("varepsilon", 'ε'),
        ("zeta", 'ζ'),
        ("eta", 'η'),
        ("theta", 'θ'),
        ("vartheta", 'ϑ'),
        ("iota", 'ι'),
        ("kappa", 'κ'),
        ("lambda", 'λ'),
        ("mu", 'μ'),
        ("nu", 'ν'),
        ("xi", 'ξ'),
        ("pi", 'π'),
        ("varpi", 'ϖ'),
        ("rho", 'ρ'),
        ("varrho", 'ϱ'),
        ("sigma", 'σ'),
        ("varsigma", 'ς'),
        ("tau", 'τ'),
        ("upsilon", 'υ'),
        ("phi", 'ϕ'),
        ("varphi", 'φ'),
        ("chi", 'χ'),
        ("psi", 'ψ'),
        ("omega", 'ω'),
        ("Gamma", 'Γ'),
        ("Delta", 'Δ'),
        ("Theta", 'Θ'),
        ("Lambda", 'Λ'),
        ("Xi", 'Ξ'),
        ("Pi", 'Π'),
        ("Sigma", 'Σ'),
        ("Upsilon", 'Υ'),
        ("Phi", 'Φ'),
        ("Psi", 'Ψ'),
        ("Omega", 'Ω')
      ]
    bins =
      [ ("pm", '±'),
        ("mp", '∓'),
        ("times", '×'),
        ("div", '÷'),
        ("cdot", '⋅'),
        ("circ", '∘'),
        ("bullet", '∙'),
        ("cup", '∪'),
        ("cap", '∩'),
        ("oplus", '⊕'),
        ("ominus", '⊖'),
        ("otimes", '⊗'),
        ("wedge", '∧'),
        ("land", '∧'),
        ("vee", '∨'),
        ("lor", '∨'),
        ("setminus", '⧵'),
        ("ast", '∗'),
        ("star", '⋆'),
        ("diamond", '⋄'),
        ("dagger", '†'),
        ("ddagger", '‡'),
        ("sqcup", '⊔'),
        ("sqcap", '⊓'),
        ("uplus", '⊎'),
        ("odot", '⊙'),
        ("oslash", '⊘'),
        ("bigcirc", '◯'),
        ("wr", '≀'),
        ("amalg", '⨿'),
        ("triangleleft", '◁'),
        ("triangleright", '▷'),
        ("ltimes", '⋉'),
        ("rtimes", '⋊'),
        ("intercal", '⊺'),
        ("barwedge", '⊼'),
        ("veebar", '⊻'),
        ("boxplus", '⊞'),
        ("boxtimes", '⊠'),
        ("circledast", '⊛'),
        ("smallsetminus", '∖')
      ]
    rels =
      [ ("leq", '≤'),
        ("le", '≤'),
        ("geq", '≥'),
        ("ge", '≥'),
        ("neq", '≠'),
        ("ne", '≠'),
        ("equiv", '≡'),
        ("approx", '≈'),
        ("sim", '∼'),
        ("simeq", '≃'),
        ("cong", '≅'),
        ("propto", '∝'),
        ("in", '∈'),
        ("notin", '∉'),
        ("ni", '∋'),
        ("subset", '⊂'),
        ("supset", '⊃'),
        ("subseteq", '⊆'),
        ("supseteq", '⊇'),
        ("to", '→'),
        ("rightarrow", '→'),
        ("leftarrow", '←'),
        ("gets", '←'),
        ("Rightarrow", '⇒'),
        ("Leftarrow", '⇐'),
        ("Leftrightarrow", '⇔'),
        ("leftrightarrow", '↔'),
        ("iff", '⟺'),
        ("implies", '⟹'),
        ("mapsto", '↦'),
        ("longrightarrow", '⟶'),
        ("longmapsto", '⟼'),
        ("ll", '≪'),
        ("gg", '≫'),
        ("perp", '⊥'),
        ("mid", '∣'),
        ("parallel", '∥'),
        ("prec", '≺'),
        ("succ", '≻'),
        ("models", '⊨'),
        ("vdash", '⊢'),
        ("Downarrow", '⇓'),
        ("Uparrow", '⇑'),
        ("downarrow", '↓'),
        ("uparrow", '↑'),
        ("hookrightarrow", '↪'),
        ("hookleftarrow", '↩'),
        ("twoheadrightarrow", '↠'),
        ("rightrightarrows", '⇉'),
        ("Longrightarrow", '⟹'),
        ("longleftarrow", '⟵'),
        ("Longleftrightarrow", '⟺'),
        ("nsubseteq", '⊈'),
        ("lhd", '⊲'),
        ("unlhd", '⊴'),
        -- PROTOTYPE: more relations of amssymb (\\therefore and \\because are relations there)
        ("subsetneq", '⊊'),
        ("supsetneq", '⊋'),
        ("nsupseteq", '⊉'),
        ("nsubset", '⊄'),
        ("preceq", '⪯'),
        ("succeq", '⪰'),
        ("therefore", '∴'),
        ("because", '∵'),
        ("nleq", '≰'),
        ("ngeq", '≱'),
        ("nmid", '∤'),
        ("nparallel", '∦'),
        ("leqslant", '⩽'),
        ("geqslant", '⩾'),
        ("lesssim", '≲'),
        ("gtrsim", '≳'),
        ("dashv", '⊣'),
        ("Vdash", '⊩'),
        ("vDash", '⊨'),
        ("nvdash", '⊬'),
        ("nvDash", '⊭'),
        ("sqsubseteq", '⊑'),
        ("sqsupseteq", '⊒'),
        ("asymp", '≍'),
        ("doteq", '≐'),
        ("approxeq", '≊'),
        ("rightleftharpoons", '⇌'),
        ("leftrightarrows", '⇆'),
        ("nrightarrow", '↛'),
        ("rightharpoonup", '⇀'),
        ("longleftrightarrow", '⟷'),
        ("Longleftarrow", '⟸'),
        ("rhd", '⊳'),
        ("unrhd", '⊵'),
        ("multimap", '⊸'),
        ("leftleftarrows", '⇇'),
        ("rightarrowtail", '↣'),
        ("leftarrowtail", '↢'),
        ("circlearrowleft", '↺'),
        ("circlearrowright", '↻'),
        ("trianglelefteq", '⊴'),
        ("trianglerighteq", '⊵'),
        ("lessdot", '⋖'),
        ("gtrdot", '⋗'),
        ("leadsto", '⇝'),
        ("rightsquigarrow", '⇝'),
        ("twoheadleftarrow", '↞'),
        ("Rightarrow", '⇒'),
        ("Lleftarrow", '⇚'),
        ("Rrightarrow", '⇛'),
        ("upharpoonright", '↾'),
        ("nRightarrow", '⇏'),
        ("nleftarrow", '↚'),
        ("nLeftrightarrow", '⇎'),
        ("ncong", '≇'),
        ("nsim", '≁'),
        ("prec", '≺'),
        ("smile", '⌣'),
        ("frown", '⌢'),
        ("vartriangleleft", '⊲'),
        ("vartriangleright", '⊳'),
        ("ntrianglelefteq", '⋬'),
        ("sqsubset", '⊏'),
        ("sqsupset", '⊐')
      ]
    ords =
      [ ("infty", '∞'),
        ("partial", '∂'),
        ("nabla", '∇'),
        ("ell", 'ℓ'),
        ("hbar", 'ℏ'),
        ("forall", '∀'),
        ("exists", '∃'),
        ("emptyset", '∅'),
        ("varnothing", '∅'),
        ("prime", '′'),
        ("angle", '∠'),
        ("triangle", '△'),
        ("neg", '¬'),
        ("lnot", '¬'),
        ("Re", 'ℜ'),
        ("Im", 'ℑ'),
        ("aleph", 'ℵ'),
        ("vdots", '⋮'),
        ("ddots", '⋱'),
        ("imath", 'ı'),
        ("jmath", 'ȷ'),
        ("top", '⊤'),
        ("bot", '⊥'),
        ("vert", '|'),
        ("Vert", '‖'),
        ("wp", '℘'),
        ("square", '□'),
        ("blacksquare", '■'),
        ("checkmark", '✓'),
        ("lrcorner", '⌟'),
        ("llcorner", '⌞'),
        ("urcorner", '⌝'),
        ("ulcorner", '⌜'),
        ("qed", '□'),
        ("nexists", '∄'),
        ("complement", '∁'),
        ("mho", '℧'),
        ("Box", '□'),
        ("Diamond", '◇'),
        ("flat", '♭'),
        ("sharp", '♯'),
        ("natural", '♮'),
        ("clubsuit", '♣'),
        ("spadesuit", '♠'),
        ("heartsuit", '♡'),
        ("diamondsuit", '♢'),
        ("S", '§'),
        ("P", '¶'),
        ("beth", 'ℶ'),
        ("gimel", 'ℷ'),
        ("|", '‖'),
        ("backslash", '\\'),
        ("%", '%'),
        ("$", '$'),
        ("#", '#'),
        ("&", '&'),
        ("_", '_')
      ]
    opens = [("langle", '⟨'), ("lfloor", '⌊'), ("lceil", '⌈'), ("{", '{'), ("lbrace", '{'), ("lbrack", '['), ("lvert", '|'), ("lVert", '‖')]
    closes = [("rangle", '⟩'), ("rfloor", '⌋'), ("rceil", '⌉'), ("}", '}'), ("rbrace", '}'), ("rbrack", ']'), ("rvert", '|'), ("rVert", '‖')]

-- | The class of a character written directly.
charClass :: Char -> AtomClass
charClass c
  | c `elem` ("+-*\x2212±∓×÷⋅∘∪∩⊕⊗∧∨" :: String) = Bin
  | c `elem` ("=<>:≤≥≠≡≈∼→←⇒⇔∈⊂⊃⊆⊇" :: String) = Rel
  | c `elem` ("([" :: String) = Open
  | c `elem` (")]!?" :: String) = Close
  | c `elem` (",;" :: String) = Punct
  -- the period and the solidus are ordinary, as TeX's mathcodes make them (0.6 is one number), though \\ldotp names the period as Punct
  | c `elem` ("./" :: String) = Ord
  -- a character written directly has the class of the command that names it (unicode-math)
  | Just cls <- Map.lookup c classOfChar = cls
  | otherwise = Ord

classOfChar :: Map Char AtomClass
classOfChar =
  let entries = Map.elems symbols
      -- a character some command names as Ord (| by \\vert) stays Ord when written directly
      ords = [c | (c, Ord) <- entries]
   in Map.fromListWith (\_ old -> old) [(c, cls) | (c, cls) <- entries, cls /= Ord, c `notElem` ords]

-- | A large operator written as its character (unicode-math): @∑@ is @\\sum@.
bigOperatorChar :: Char -> Maybe BigOp
bigOperatorChar c = listToMaybe [b | name <- bigOperatorNames, Just b <- [bigOperator name], boChar b == c]

data BigOp = BigOp {boChar :: !Char, boLimits :: !Bool}

-- | Large operators: their character and whether they take limits in display style.
bigOperator :: Text -> Maybe BigOp
bigOperator name = Map.lookup name ops
  where
    ops = Map.fromList bigOperatorTable

bigOperatorNames :: [Text]
bigOperatorNames = map fst bigOperatorTable

bigOperatorTable :: [(Text, BigOp)]
bigOperatorTable =
  [ ("sum", BigOp '∑' True),
    ("prod", BigOp '∏' True),
    ("coprod", BigOp '∐' True),
    ("int", BigOp '∫' False),
    ("iint", BigOp '∬' False),
    ("iiint", BigOp '∭' False),
    ("oint", BigOp '∮' False),
    ("bigcup", BigOp '⋃' True),
    ("bigcap", BigOp '⋂' True),
    ("bigoplus", BigOp '⨁' True),
    ("bigsqcup", BigOp '⨆' True),
    ("bigodot", BigOp '⨀' True),
    ("biguplus", BigOp '⨄' True),
    ("coprod", BigOp '∐' True),
    ("bigotimes", BigOp '⨂' True),
    ("bigvee", BigOp '⋁' True),
    ("bigwedge", BigOp '⋀' True)
  ]

-- | Operator names: their text and whether they take limits in display style.
operatorName :: Text -> Maybe (Text, Bool)
operatorName name = Map.lookup name operatorNames

-- | Whether the operator set as this text takes limits in display style.
operatorLimits :: Text -> Bool
operatorLimits t = or (lookup t (Map.elems operatorNames))

operatorNames :: Map Text (Text, Bool)
operatorNames =
  Map.fromList $
    [(n, (n, False)) | n <- ["sin", "cos", "tan", "cot", "sec", "csc", "log", "ln", "exp", "arg", "dim", "ker", "deg", "hom", "sinh", "cosh", "tanh", "arcsin", "arccos", "arctan", "lg"]]
      <> [(n, (n, True)) | n <- ["lim", "max", "min", "sup", "inf", "det", "gcd", "Pr"]]
      <> [("limsup", ("lim sup", True)), ("liminf", ("lim inf", True))]

-- | Spacing commands, in mu (18 mu = 1 em).
spaceOf :: Text -> Maybe Rational
spaceOf name = lookup name [(",", 3), (":", 4), (">", 4), (";", 5), ("!", -3), ("quad", 18), ("qquad", 36), (" ", 6), ("enspace", 9), ("thinspace", 3), ("medspace", 4), ("thickspace", 5)]

-- | Accents: the combining character and whether it stretches over its base.
accentOf :: Text -> Maybe (Char, Bool)
accentOf name =
  lookup
    name
    [ ("hat", ('\x0302', False)),
      ("check", ('\x030C', False)),
      ("tilde", ('\x0303', False)),
      ("acute", ('\x0301', False)),
      ("grave", ('\x0300', False)),
      ("dot", ('\x0307', False)),
      ("ddot", ('\x0308', False)),
      ("breve", ('\x0306', False)),
      ("bar", ('\x0304', False)),
      ("vec", ('\x20D7', False)),
      ("widehat", ('\x0302', True)),
      ("widetilde", ('\x0303', True))
    ]

-- | A delimiter after \left, \right, \middle or \big: its character, or Nothing for the null delimiter @.@.
delimiterOf :: Either Text Char -> Maybe (Maybe Char)
delimiterOf = \case
  Right '.' -> Just Nothing
  Right c | c `elem` ("()[]|/" :: String) -> Just (Just c)
  Right '<' -> Just (Just '⟨')
  Right '>' -> Just (Just '⟩')
  Left n -> case n of
    "{" -> Just (Just '{')
    "}" -> Just (Just '}')
    "lbrace" -> Just (Just '{')
    "rbrace" -> Just (Just '}')
    "lbrack" -> Just (Just '[')
    "rbrack" -> Just (Just ']')
    "langle" -> Just (Just '⟨')
    "rangle" -> Just (Just '⟩')
    "lfloor" -> Just (Just '⌊')
    "rfloor" -> Just (Just '⌋')
    "lceil" -> Just (Just '⌈')
    "rceil" -> Just (Just '⌉')
    "vert" -> Just (Just '|')
    "lvert" -> Just (Just '|')
    "rvert" -> Just (Just '|')
    "Vert" -> Just (Just '‖')
    "|" -> Just (Just '‖')
    "lVert" -> Just (Just '‖')
    "rVert" -> Just (Just '‖')
    "uparrow" -> Just (Just '↑')
    "downarrow" -> Just (Just '↓')
    _ -> Nothing
  _ -> Nothing

-- | The alphabets of \mathrm and the others.
data Variant
  = VNormal
  | VUpright
  | VItalic
  | VBold
  | VBoldItalic
  | -- | \\boldsymbol: TeX's bold math italic for letters, bold upright for capital Greek and digits
    VBoldSymbol
  | VDoubleStruck
  | VScript
  | VBoldScript
  | VFraktur
  | VBoldFraktur
  | VSans
  | VSansBold
  | VSansItalic
  | VSansBoldItalic
  | VMono
  deriving stock (Eq, Show)

{- | The alphabet commands of LaTeX and unicode-math. PROTOTYPE: unicode-math's
\\mathbf and \\symbf are taken as bold upright for Latin and Greek alike
(its bold-style=ISO and the other options are not modelled).
-}
variantOf :: Text -> Maybe Variant
variantOf name =
  lookup
    name
    [ ("mathrm", VUpright),
      ("symrm", VUpright),
      ("symup", VUpright),
      ("mathup", VUpright),
      ("operatorname", VUpright),
      ("mathnormal", VNormal),
      ("symnormal", VNormal),
      ("mathit", VItalic),
      ("symit", VItalic),
      ("mathbf", VBold),
      ("symbf", VBold),
      ("mathbfup", VBold),
      ("symbfup", VBold),
      ("mathbfit", VBoldItalic),
      ("symbfit", VBoldItalic),
      ("bm", VBoldSymbol),
      ("boldsymbol", VBoldSymbol),
      ("mathbb", VDoubleStruck),
      ("symbb", VDoubleStruck),
      ("Bbb", VDoubleStruck),
      ("mathcal", VScript),
      ("symcal", VScript),
      ("mathscr", VScript),
      ("symscr", VScript),
      ("mathbfcal", VBoldScript),
      ("symbfcal", VBoldScript),
      ("mathbfscr", VBoldScript),
      ("symbfscr", VBoldScript),
      ("mathfrak", VFraktur),
      ("symfrak", VFraktur),
      ("mathbffrak", VBoldFraktur),
      ("symbffrak", VBoldFraktur),
      ("mathsf", VSans),
      ("symsf", VSans),
      ("mathsfup", VSans),
      ("symsfup", VSans),
      ("mathbfsf", VSansBold),
      ("symbfsf", VSansBold),
      ("mathbfsfup", VSansBold),
      ("symbfsfup", VSansBold),
      ("mathsfit", VSansItalic),
      ("symsfit", VSansItalic),
      ("mathbfsfit", VSansBoldItalic),
      ("symbfsfit", VSansBoldItalic),
      ("mathtt", VMono),
      ("symtt", VMono)
    ]

{- | The character of a letter or digit in an alphabet (the Mathematical
Alphanumeric Symbols block). Normal: Latin letters and lower-case Greek in
italic, the rest upright, as TeX sets them. A character the alphabet has
no letter for stays as it is.
-}
styleChar :: Variant -> Char -> Char
styleChar v c = case v of
  VNormal
    | isLatin c -> italicLatin c
    | isLowerGreek c -> greek 0x1D6E2 c
    | otherwise -> c
  VItalic
    | isLatin c -> italicLatin c
    | otherwise -> greek 0x1D6E2 c
  VUpright -> c
  VBold
    | isGreek c -> greek 0x1D6A8 c
    | otherwise -> latin 0x1D400 (Just 0x1D7CE) c
  VBoldItalic
    | isGreek c -> greek 0x1D71C c
    | otherwise -> latin 0x1D468 Nothing c
  VBoldSymbol
    | isLatin c -> latin 0x1D468 Nothing c
    | isLowerGreek c -> greek 0x1D71C c
    | isGreek c -> greek 0x1D6A8 c
    | otherwise -> latin 0x1D400 (Just 0x1D7CE) c
  VSans -> latin 0x1D5A0 (Just 0x1D7E2) c
  VSansBold
    | isGreek c -> greek 0x1D756 c
    | otherwise -> latin 0x1D5D4 (Just 0x1D7EC) c
  VSansItalic -> latin 0x1D608 Nothing c
  VSansBoldItalic
    | isGreek c -> greek 0x1D790 c
    | otherwise -> latin 0x1D63C Nothing c
  VMono -> latin 0x1D670 (Just 0x1D7F6) c
  VDoubleStruck -> exceptions [('C', 'ℂ'), ('H', 'ℍ'), ('N', 'ℕ'), ('P', 'ℙ'), ('Q', 'ℚ'), ('R', 'ℝ'), ('Z', 'ℤ')] (latin 0x1D538 (Just 0x1D7D8)) c
  VScript -> exceptions [('B', 'ℬ'), ('E', 'ℰ'), ('F', 'ℱ'), ('H', 'ℋ'), ('I', 'ℐ'), ('L', 'ℒ'), ('M', 'ℳ'), ('R', 'ℛ'), ('e', 'ℯ'), ('g', 'ℊ'), ('o', 'ℴ')] (latin 0x1D49C Nothing) c
  VBoldScript -> latin 0x1D4D0 Nothing c
  VFraktur -> exceptions [('C', 'ℭ'), ('H', 'ℌ'), ('I', 'ℑ'), ('R', 'ℜ'), ('Z', 'ℨ')] (latin 0x1D504 Nothing) c
  VBoldFraktur -> latin 0x1D56C Nothing c
  where
    exceptions table f x = fromMaybe (f x) (lookup x table)
    isLatin x = isAsciiLower x || isAsciiUpper x
    latin base digits x
      | isAsciiUpper x = chr (base + ord x - ord 'A')
      | isAsciiLower x = chr (base + 26 + ord x - ord 'a')
      | isDigit x, Just d <- digits = chr (d + ord x - ord '0')
      | otherwise = x
    italicLatin x
      | x == 'h' = 'ℎ'
      | otherwise = latin 0x1D434 Nothing x
    isLowerGreek x = (x >= 'α' && x <= 'ω') || x `elem` lunates
    isUpperGreek x = (x >= 'Α' && x <= 'Ω' && x /= '\x03A2') || x == 'ϴ' || x == '∇'
    isGreek x = isLowerGreek x || isUpperGreek x || x == '∂'
    -- the Greek of an alphabet from its capital Alpha: 25 capitals with
    -- theta symbol in the gap of U+03A2, nabla, 25 small letters with final
    -- sigma, partial, then the six variant forms
    lunates = "ϵϑϰϕϱϖ" :: String
    greek base x
      | x >= 'Α' && x <= 'Ω' && x /= '\x03A2' = chr (base + ord x - ord 'Α')
      | x == 'ϴ' = chr (base + 0x11)
      | x == '∇' = chr (base + 25)
      | x >= 'α' && x <= 'ω' = chr (base + 26 + ord x - ord 'α')
      | x == '∂' = chr (base + 51)
      | Just n <- lookup x (zip lunates [52 ..]) = chr (base + n)
      | otherwise = x
