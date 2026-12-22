{- | The US English patterns and exceptions of hyph-utf8, bundled at a fixed
commit (golem-layout ADR 0001; data/hyphenation/README.md). The files are
embedded by a module generated from them (root ADR 0779), so they cannot
change at run time.
-}
module Golem.Layout.Hyphenation.EnUs
  ( englishUS,
  )
where

import Golem.Layout.Hyphenation
import Golem.Layout.Hyphenation.EnUs.Embedded qualified as Embedded

{- | Two letters at least before a break and three after, as hyph-utf8 sets
for en-us.
-}
englishUS :: Patterns
englishUS =
  withExceptions Embedded.exceptionsText (parsePatterns 2 3 Embedded.patternsText)
