-- | Diagnostics shared by source and evaluated arguments (root ADR 0518).
module Golem.Eval.LiteralChecks
  ( NameRule (..),
    literalNameDiagnostic,
    proofCommentDiagnostic,
    tcyNumberNotice,
  )
where

import Data.Char (isAscii, isDigit)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Syntax (Diagnostic, Profile (..), Severity (..), SrcSpan, diagnostic, notice)

-- | The named values whose presence is checked in the corresponding table.
data NameRule
  = KentenShapeName
  | SwatchName
  | CharacterStyleName
  deriving stock (Eq, Show)

-- | The caller supplies the names available for this rule at the call site.
literalNameDiagnostic :: NameRule -> (Text -> Bool) -> SrcSpan -> Text -> Maybe Diagnostic
literalNameDiagnostic rule known sp name
  | known name = Nothing
  | otherwise = Just (diagnostic code Error sp (message <> name))
  where
    (code, message) = case rule of
      KentenShapeName -> ("G02039", "未知の圏点の形です: ")
      SwatchName -> ("G02017", "style.toml にないスウォッチです: ")
      CharacterStyleName -> ("G02018", "定義されていない文字スタイルです: ")

proofCommentDiagnostic :: Profile -> SrcSpan -> Maybe Diagnostic
proofCommentDiagnostic Dev _ = Nothing
proofCommentDiagnostic Prod sp = Just (diagnostic "G02005" Warning sp "校正用のコメントが残っています")

-- | A sequence of ASCII digits can also use the numeric tcy command.
tcyNumberNotice :: SrcSpan -> Text -> Maybe Diagnostic
tcyNumberNotice sp text
  | not (T.null text) && T.all isDigit text && T.all isAscii text =
      Just (notice "G02063" sp ("数の縦中横は [number-text " <> text <> " style=tcy] でも書けます"))
  | otherwise = Nothing
