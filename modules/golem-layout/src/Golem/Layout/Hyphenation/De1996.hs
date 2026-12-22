{- | The German (reformed orthography of 1996) patterns of hyph-utf8, bundled at a fixed
commit (docs/adr ADR 0276; data/hyphenation/README.md). The files are
embedded by a module generated from them (root ADR 0779), so they cannot
change at run time.
-}
module Golem.Layout.Hyphenation.De1996
  ( german,
  )
where

import Golem.Layout.Hyphenation
import Golem.Layout.Hyphenation.De1996.Embedded qualified as Embedded

-- | Two letters at least before a break and two after, as hyph-utf8 sets for de-1996.
german :: Patterns
german = parsePatterns 2 2 Embedded.patternsText
