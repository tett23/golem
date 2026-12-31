-- | Batch files of Windows, as Microsoft Learn describes the commands.
module DosBatSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "DosBat"
    [ gives DosBat "echo: off, and a message" "@echo off\nEcho on air\necho.x" [(Operator, "@"), (BuiltIn, "echo"), (Keyword, "off"), (BuiltIn, "Echo"), (BuiltIn, "echo")],
      gives DosBat "rem: comments" "rem a \"b & c\n@REM\nremove" [(Comment, "rem a \"b & c"), (Operator, "@"), (Comment, "REM")],
      gives DosBat "goto: labels" "goto :EOF\n:end x\ngoto end\n:: note" [(ControlFlow, "goto"), (Other, ":EOF"), (Other, ":end"), (ControlFlow, "goto"), (Other, "end"), (Comment, ":: note")],
      gives DosBat "call: a label and the parameters" "call :sub \"%~dp0\" %1 %* %~nx1.txt" [(BuiltIn, "call"), (Other, ":sub"), (String', "\""), (Variable, "%~dp0"), (String', "\""), (Variable, "%1"), (Variable, "%*"), (Variable, "%~nx1")],
      gives DosBat "if: the tests" "if not exist \"a b\" md x\nIF /i %1==go (cd y) ELSE dir" [(ControlFlow, "if"), (Keyword, "not"), (Keyword, "exist"), (String', "\"a b\""), (BuiltIn, "md"), (ControlFlow, "IF"), (Attribute, "/i"), (Variable, "%1"), (Operator, "=="), (BuiltIn, "cd"), (ControlFlow, "ELSE"), (BuiltIn, "dir")],
      gives DosBat "if: the comparisons" "if %ERRORLEVEL% NEQ 0 exit /b 1" [(ControlFlow, "if"), (Variable, "%ERRORLEVEL%"), (Keyword, "NEQ"), (DecVal, "0"), (BuiltIn, "exit"), (Attribute, "/b"), (DecVal, "1")],
      gives DosBat "for: the set and the variables" "for /l %%i in (1,1,10) do echo %%i\nfor %%f in (*.c) do type %%~nf" [(ControlFlow, "for"), (Attribute, "/l"), (Variable, "%%i"), (Keyword, "in"), (DecVal, "1"), (DecVal, "1"), (DecVal, "10"), (Keyword, "do"), (BuiltIn, "echo"), (Variable, "%%i"), (ControlFlow, "for"), (Variable, "%%f"), (Keyword, "in"), (Keyword, "do"), (BuiltIn, "type"), (Variable, "%%~nf")],
      gives DosBat "for: the output of a command" "for /f \"tokens=1\" %%a in ('dir /b') do (" [(String', "\"tokens=1\""), (Variable, "%%a"), (Keyword, "in"), (String', "'dir /b'"), (Keyword, "do")],
      gives DosBat "set: a value, and quotation marks around it" "set A=b c\nset \"B=%A%;d\"\nset /p C=Name:" [(BuiltIn, "set"), (Variable, "A"), (Operator, "="), (BuiltIn, "set"), (String', "\""), (Variable, "B"), (Operator, "="), (Variable, "%A%"), (String', ";d\""), (Attribute, "/p"), (Variable, "C"), (Operator, "=")],
      gives DosBat "set: /a computes" "set /a n=0x1F + 010 * (m - 5), k+=1" [(Attribute, "/a"), (Variable, "n"), (Operator, "="), (BaseN, "0x1F"), (Operator, "+"), (BaseN, "010"), (Operator, "*"), (Variable, "m"), (Operator, "-"), (DecVal, "5"), (Operator, ","), (Variable, "k"), (Operator, "+="), (DecVal, "1")],
      gives DosBat "cmd: operators and escapes" "dir ^& x && cls || ver | more" [(BuiltIn, "dir"), (SpecialChar, "^&"), (Operator, "&&"), (BuiltIn, "cls"), (Operator, "||"), (BuiltIn, "ver"), (Operator, "|"), (BuiltIn, "more")],
      gives DosBat "cmd: delayed expansion" "echo !n! 100%% !" [(BuiltIn, "echo"), (Variable, "!n!"), (SpecialChar, "%%")],
      gives DosBat "redirection operators" "dir>>a.txt 2>&1" [(BuiltIn, "dir"), (Operator, ">>"), (Operator, "2>&1")],
      plain DosBat "a command name among the arguments" "copy echo.txt set\nmytool dir if" ["echo", "set", "mytool", "dir", "if"],
      gives DosBat "goto: a label without a name is a remark" ":: set x" [(Comment, ":: set x")],
      gives DosBat "set: a part of the value, and a replacement" "echo %X:~4,2% !Y:old=new!" [(Variable, "%X:~4,2%"), (Variable, "!Y:old=new!")],
      gives DosBat "an open string ends with the line" "echo \"abc\ncls" [(String', "\"abc"), (BuiltIn, "cls")]
    ]

-- | What opens a nesting, for the invariants.
opens :: [Text]
opens = ["(", "if ", "else ", "set /a (", "%", "for %%a in ("]
