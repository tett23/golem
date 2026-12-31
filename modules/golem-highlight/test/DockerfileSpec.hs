-- | Dockerfile: the Dockerfile reference of Docker.
module DockerfileSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestName, TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Dockerfile"
    [ is
        "Parser directives: at the top alone"
        "# syntax=docker/dockerfile:1\n#Check = error=true\n# a\n# escape=`\n"
        [(Comment, "# "), (CommentVar, "syntax=docker/dockerfile:1"), (Comment, "#"), (CommentVar, "Check = error=true"), (Comment, "# a"), (Comment, "# escape=`")],
      is "Format: comments, instructions in any case" "  # it's\nworkdir /a # b\nFrom x" [(Comment, "# it's"), (Keyword, "workdir"), (Keyword, "From")],
      none "Format: # within a line" "WORKDIR /a # b" ["#", "/a"],
      none "Format: other text" "running \"x\"\nrun-it 1\n..." ["run", "x", "1", "."],
      is
        "escape: an instruction over lines, with a comment inside"
        "LABEL a=1 \\\n  # b\n  c=\"d \\\n e\"\nUSER f"
        [(Keyword, "LABEL"), (Operator, "="), (SpecialChar, "\\"), (Comment, "# b"), (Operator, "="), (String', "\"d "), (SpecialChar, "\\"), (String', " e\""), (Keyword, "USER")],
      is "escape: the backtick" "# escape=`\nCOPY a `\n b\\\nRUN dir `\n \"c\"" [(Keyword, "COPY"), (SpecialChar, "`"), (Keyword, "RUN"), (SpecialChar, "`"), (String', "\"c\"")],
      is
        "Environment replacement"
        "WORKDIR $a/${b}_${c:-d$e}\\$f"
        [(Keyword, "WORKDIR"), (Variable, "$a"), (Variable, "${b}"), (Variable, "${c"), (Operator, ":-"), (Variable, "$e}"), (SpecialChar, "\\$")],
      is "Environment replacement: patterns" "USER ${a##*/}${b/c/d}" [(Variable, "${a"), (Operator, "##"), (Variable, "}${b"), (Operator, "/"), (Operator, "/"), (Variable, "}")],
      is "Environment replacement: not closed" "USER ${a:-b\nUSER c" [(Variable, "${a"), (Operator, ":-"), (Keyword, "USER")],
      is
        "FROM"
        "FROM --platform=$P golang:1 as build"
        [(Keyword, "FROM"), (Operator, "--platform="), (Variable, "$P"), (Keyword, "as")],
      none "FROM: the image and the name" "FROM golang:1.23 AS build" ["golang", "1.23", "build"],
      is
        "ENV: key=value"
        "ENV A=1 B=\"x \\\"$y\" C='$z'"
        [(Variable, "A"), (Operator, "="), (Variable, "B"), (Operator, "="), (String', "\"x "), (SpecialChar, "\\\""), (Variable, "$y"), (String', "\""), (Variable, "C"), (Operator, "="), (String', "'$z'")],
      is "ENV: key value" "ENV ONE TWO= THREE=x" [(Keyword, "ENV"), (Variable, "ONE")],
      none "ENV: key value: the rest of the line" "ENV ONE TWO= THREE=x" ["TWO", "THREE"],
      is "ARG: more than one" "ARG a b=2" [(Keyword, "ARG"), (Variable, "a"), (Variable, "b"), (Operator, "=")],
      is "EXPOSE: numbers" "EXPOSE 80/tcp 443" [(Keyword, "EXPOSE"), (DecVal, "80"), (DecVal, "443")],
      is
        "Shell form: the shell"
        "RUN --mount=type=cache,target=/r if a; then \\\n  # b\n  echo \"$c\"; fi\nCMD echo x"
        [(Keyword, "RUN"), (Operator, "--mount=type=cache,target=/r"), (ControlFlow, "if"), (ControlFlow, "then"), (Comment, "# b"), (BuiltIn, "echo"), (String', "\""), (Variable, "$c"), (String', "\""), (ControlFlow, "fi"), (Keyword, "CMD"), (BuiltIn, "echo")],
      is "Exec form" "CMD [\"a\", \"b\\n$c\"]" [(Keyword, "CMD"), (String', "\"a\""), (String', "\"b"), (SpecialChar, "\\n"), (String', "$c\"")],
      is "Exec form: a test of the shell is none" "RUN [ \"$a\" = b ] && c" [(BuiltIn, "["), (Variable, "$a"), (BuiltIn, "]")],
      is "SHELL, VOLUME: not closed" "SHELL [\"/bin/sh\",\nVOLUME [\"/a" [(Keyword, "SHELL"), (String', "\"/bin/sh\""), (Keyword, "VOLUME"), (String', "\"/a")],
      is "HEALTHCHECK, ONBUILD" "HEALTHCHECK --retries=3 CMD exit 1\nHEALTHCHECK NONE\nONBUILD COPY . ." [(Keyword, "HEALTHCHECK"), (Operator, "--retries=3"), (Keyword, "CMD"), (Keyword, "HEALTHCHECK"), (Keyword, "NONE"), (Keyword, "ONBUILD"), (Keyword, "COPY")],
      is
        "Here-documents: RUN"
        "RUN <<EOF\necho $a\n  EOF\nEOF\nUSER b"
        [(Keyword, "RUN"), (Operator, "<<EOF"), (String', "echo "), (Variable, "$a"), (String', "  EOF"), (Operator, "EOF"), (Keyword, "USER")],
      is
        "Here-documents: more than one"
        "RUN <<A cat > a && <<B cat > b\n1\nA\n2\nB\nUSER c"
        [(Operator, "<<A"), (Operator, "<<B"), (String', "1"), (Operator, "A"), (String', "2"), (Operator, "B"), (Keyword, "USER")],
      is
        "Here-documents: COPY"
        "COPY <<EOF <<-'F' /b/\nx ${y} \\$z\nEOF\n$w\n\tF\nUSER c"
        [(Keyword, "COPY"), (Operator, "<<EOF"), (Operator, "<<-'F'"), (String', "x "), (Variable, "${y}"), (SpecialChar, "\\$"), (String', "z"), (Operator, "EOF"), (String', "$w"), (Operator, "\tF"), (Keyword, "USER")],
      is "Here-documents: not closed" "COPY <<EOF /a\nUSER b" [(Operator, "<<EOF"), (String', "USER b")],
      is "strings not closed" "LABEL a=\"b\nUSER c" [(Keyword, "LABEL"), (String', "\"b"), (Keyword, "USER")]
    ]
  where
    is :: TestName -> Text -> [(TokenKind, Text)] -> TestTree
    is = gives Dockerfile
    none :: TestName -> Text -> [Text] -> TestTree
    none = plain Dockerfile

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["USER ${a:-", "ONBUILD ", "COPY <<A ", "RUN <<A\n", "COPY \""]
