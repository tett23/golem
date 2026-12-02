-- | The constants and helpers that the tests of golem-layout share.
module Fixtures
  ( fs,
    look0,
    sp,
    sp0,
    compose,
    markFormatOf,
    wrappedLineWidth,
  )
where

import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR qualified as IR
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Layout.Look (Look)
import Golem.Layout.Wrap (Exclusion (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (Style (..))
import Golem.Syntax (FileId (..), SrcSpan, mkSpan)

-- | The font size of 'defaultComposeEnv' in the tests: 10pt.
fs :: Sp
fs = 10 * 65536

-- | The original look of 'defaultComposeEnv'.
look0 :: Look
look0 = ceLook (defaultComposeEnv fs)

-- | The empty span at the start of file 0.
sp :: SrcSpan
sp = mkSpan (FileId 0) 0 0

-- | Text at 'sp'.
sp0 :: Text -> IR.Inline
sp0 = IR.Text sp

-- | The items of a text in the environment.
compose :: ComposeEnv -> Text -> [Item]
compose env t = fst (composeInlines env [sp0 t])

{- | The format of the note marks of a style whose @[notes]@ has the
@mark-format@ given, as the product reads it from style.toml (root ADR
0495 I3); the diagnostics when it is not a format.
-}
markFormatOf :: Text -> Either Text MarkFormat
markFormatOf format =
  either (Left . T.pack . show) (Right . stNotesMarkFormat) (parseStyle (FileId 0) ("[notes]\nmark-format = \"" <> format <> "\"\n"))

{- | L*(i) for a paragraph starting @offset@ grid lines after the top of
an exclusion area (golem-layout ADR 0004): the lines beside the area lose
its width, the lines after it none (root ADR 0495 I3).
-}
wrappedLineWidth :: Sp -> Exclusion -> Int -> Int -> Sp
wrappedLineWidth full ex offset i
  | offset + i < exLines ex = full - exWidth ex
  | otherwise = full
