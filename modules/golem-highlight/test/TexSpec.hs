-- | The tokens of The TeXbook, chapters 7 and 8, and the commands of the LaTeX2e reference manual.
module TexSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Tex"
    [ gives Tex "TeXbook 8: control words and control symbols" "\\foo bar\\& \\'e\\\\" [(Function, "\\foo"), (Function, "\\&"), (Function, "\\'"), (Function, "\\\\")],
      gives Tex "TeXbook 7: comments" "a % b $\n\\% c" [(Comment, "% b $"), (Function, "\\%")],
      plain Tex "TeXbook 7: the other special characters" "{a} & #1 ^_ ~" ["{", "&", "#", "^", "_", "~"],
      gives Tex "TeXbook 16: math" "a $x^2+\\alpha$ b $$y$$" [(SpecialString, "$x^2+"), (SpecialChar, "\\alpha"), (SpecialString, "$"), (SpecialString, "$$y$$")],
      gives Tex "TeXbook 14: an empty line ends math" "$5 a\nb\n\n\\foo" [(SpecialString, "$5 a"), (SpecialString, "b"), (Function, "\\foo")],
      gives Tex "LaTeX 16: math" "\\(x\\) \\[y % c\n\\frac12\\]" [(SpecialString, "\\(x\\)"), (SpecialString, "\\[y "), (Comment, "% c"), (SpecialChar, "\\frac"), (SpecialString, "12\\]")],
      gives Tex "LaTeX 8: environments" "\\begin{center}a\\end{center}" [(Keyword, "\\begin"), (Extension, "center"), (Keyword, "\\end"), (Extension, "center")],
      gives Tex "LaTeX 8.9: environments of math" "\\begin{equation}\nx \\le y\n\\end{equation} z" [(Extension, "equation"), (SpecialString, "x "), (SpecialChar, "\\le"), (SpecialString, " y"), (Keyword, "\\end"), (Extension, "equation")],
      gives Tex "LaTeX 8.27: verbatim" "\\begin{verbatim}\n\\foo % $\n\\end{verbatim} \\foo" [(Extension, "verbatim"), (VerbatimString, "\\foo % $"), (Keyword, "\\end"), (Extension, "verbatim"), (Function, "\\foo")],
      gives Tex "LaTeX 8.27.1: \\verb" "\\verb|\\a % | \\verb*+$+ \\b" [(Function, "\\verb"), (VerbatimString, "|\\a % |"), (Function, "\\verb*"), (VerbatimString, "+$+"), (Function, "\\b")],
      gives Tex "LaTeX 3, 6, 7: classes, sections, references" "\\documentclass[12pt]{article} \\section{A} \\ref{b}" [(BuiltIn, "\\documentclass"), (Extension, "article"), (Keyword, "\\section"), (Keyword, "\\ref"), (Extension, "b")],
      plain Tex "TeXbook 8: digits are characters" "\\hskip 1em 12pt" ["1", "12"],
      gives Tex "omissions" "\\begin{verbatim}\na\n..." [(Keyword, "\\begin"), (VerbatimString, "a"), (VerbatimString, "...")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["{", "$", "\\[", "\\(a", "\\begin{equation}", "\\begin{verbatim}"]
