{- | The tokens of PowerShell, from the PowerShell language specification and the about_ topics of PowerShell 7.5.
The names of the tests are the sections.
-}
module PowerShellSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "PowerShell"
    [ gives
        PowerShell
        "about_Language_Keywords"
        "function Get-It { param($a) if ($a) { return 1 } }"
        [(Keyword, "function"), (Function, "Get-It"), (Operator, "{"), (Keyword, "param"), (Operator, "("), (Variable, "$a"), (Operator, ")"), (ControlFlow, "if"), (Operator, "("), (Variable, "$a"), (Operator, ")"), (Operator, "{"), (ControlFlow, "return"), (DecVal, "1")],
      gives
        PowerShell
        "2.3.1: keywords in any case of letters"
        "IF ($a) { } Else { }"
        [(ControlFlow, "IF"), (ControlFlow, "Else")],
      plain
        PowerShell
        "2.3.1: a keyword as an argument"
        "git if"
        ["git", "if"],
      gives
        PowerShell
        "2.2.3 Comments"
        "$a # one\n<# two\nthree #> $b"
        [(Variable, "$a"), (Comment, "# one"), (Comment, "<# two"), (Comment, "three #>"), (Variable, "$b")],
      gives
        PowerShell
        "2.2.3 Comments: without the end"
        "<# a\nb"
        [(Comment, "<# a"), (Comment, "b")],
      gives
        PowerShell
        "about_Comment_Based_Help"
        "<#\n.SYNOPSIS\nDoes it.\n#>"
        [(Comment, "<#"), (Annotation, ".SYNOPSIS"), (Comment, "Does it.")],
      gives
        PowerShell
        "2.3.2 Variables"
        "$a + ${b c} + $env:PATH + $_ + $true + @args"
        [(Variable, "$a"), (Operator, "+"), (Variable, "${b c}"), (Operator, "+"), (Variable, "$env:PATH"), (Operator, "+"), (Variable, "$_"), (Operator, "+"), (Variable, "$true"), (Operator, "+"), (Variable, "@args")],
      gives
        PowerShell
        "2.3.3 Commands, 2.3.4 Parameters"
        "Get-ChildItem -Path x -Recurse | Sort-Object"
        [(Function, "Get-ChildItem"), (Attribute, "-Path"), (Attribute, "-Recurse"), (Operator, "|"), (Function, "Sort-Object")],
      gives
        PowerShell
        "using-aliases: an alias as a command"
        "ls | % { $_ }"
        [(Function, "ls"), (Operator, "|"), (Function, "%"), (Operator, "{"), (Variable, "$_")],
      gives
        PowerShell
        "2.3.5.1 Numeric literals"
        "1 + 0x1F + 10kb + 1.5e3 + 100L + 0b11"
        [(DecVal, "1"), (BaseN, "0x1F"), (DecVal, "10kb"), (Float', "1.5e3"), (DecVal, "100L"), (BaseN, "0b11")],
      gives
        PowerShell
        "2.3.5.2 String literals: expandable"
        "\"a $b $($c.D) `n \"\"e\"\" $env:F\""
        [(String', "\"a "), (Variable, "$b"), (String', " "), (Operator, "$("), (Variable, "$c"), (Operator, "."), (Function, "D"), (Operator, ")"), (String', " "), (SpecialChar, "`n"), (String', " "), (SpecialChar, "\"\""), (String', "e"), (SpecialChar, "\"\""), (String', " "), (Variable, "$env:F"), (String', "\"")],
      gives
        PowerShell
        "2.3.5.2 String literals: verbatim"
        "'a ''b'' $c `n'"
        [(String', "'a "), (SpecialChar, "''"), (String', "b"), (SpecialChar, "''"), (String', " $c `n'")],
      gives
        PowerShell
        "2.3.5.2 String literals: here-strings"
        "$a = @\"\nb $c \"d\"\n\"@\n$e = @'\nf $g\n'@\n1"
        [(String', "@\""), (String', "b "), (Variable, "$c"), (String', " \"d\""), (String', "\"@"), (Variable, "$e"), (VerbatimString, "@'"), (VerbatimString, "f $g"), (VerbatimString, "'@"), (DecVal, "1")],
      gives
        PowerShell
        "2.3.5.2: an open here-string"
        "@\"\na\n$b"
        [(String', "@\""), (String', "a"), (Variable, "$b")],
      gives
        PowerShell
        "2.3.6 Operators"
        "$a -eq 1 -and $b -notlike \"c\" -join \",\""
        [(Variable, "$a"), (Operator, "-eq"), (DecVal, "1"), (Operator, "-and"), (Variable, "$b"), (Operator, "-notlike"), (String', "\"c\""), (Operator, "-join"), (String', "\",\"")],
      gives
        PowerShell
        "2.3.7 Escaped characters: a line that goes on"
        "a `\n  -B"
        [(SpecialChar, "`"), (Attribute, "-B")],
      gives
        PowerShell
        "4 Types: a type literal"
        "[int]$a; [System.IO.File]::Exists($b); [string[]]$c"
        [(Operator, "["), (DataType, "int"), (Operator, "]"), (Variable, "$a"), (Operator, ";"), (Operator, "["), (DataType, "System.IO.File"), (Operator, "]::"), (Function, "Exists"), (Operator, "["), (DataType, "string"), (Operator, "[]]")],
      gives
        PowerShell
        "12 Attributes: a type right after one"
        "[Parameter()][string]$a"
        [(Attribute, "Parameter"), (Operator, "()]["), (DataType, "string"), (Operator, "]"), (Variable, "$a")],
      plain
        PowerShell
        "7.1.4 Element access: not a type"
        "$a[b]"
        ["b"],
      gives
        PowerShell
        "12 Attributes"
        "[CmdletBinding()]\n[Parameter(Mandatory = $true)]"
        [(Operator, "["), (Attribute, "CmdletBinding"), (Operator, "()]"), (Operator, "["), (Attribute, "Parameter"), (Operator, "("), (Operator, "="), (Variable, "$true")],
      gives
        PowerShell
        "7.1.2 Member access"
        "$a.B.C(1)"
        [(Variable, "$a"), (Operator, "."), (Function, "B"), (Operator, "."), (Function, "C"), (Operator, "("), (DecVal, "1")],
      gives
        PowerShell
        "8.6 The switch statement: default"
        "switch ($a) { default { } }"
        [(ControlFlow, "switch"), (ControlFlow, "default")],
      gives
        PowerShell
        "left out code"
        "function f {\n  ...\n}\n$a"
        [(Keyword, "function"), (Variable, "$a")],
      gives
        PowerShell
        "7.4 Range operator; about_Operators, the dot-sourcing operator"
        "1..10; . ./a.ps1; ../b.ps1"
        [(DecVal, "1"), (Operator, ".."), (DecVal, "10"), (Operator, ";"), (Operator, "."), (Operator, ";")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["\"$(", "$(", "@{", "(", "@("]
