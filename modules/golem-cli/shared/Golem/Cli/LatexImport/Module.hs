{- | The machine code of the module of golem import latex (root ADR 0883),
which cbits/latex-import.c has in the executable. It comes from nowhere else:
machine code of a place that others can write could run as any code.
-}
module Golem.Cli.LatexImport.Module
  ( latexImportModule,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString.Internal (unsafePackLenLiteral)
import Data.Word (Word8)
import Foreign.Ptr (minusPtr)
import GHC.Ptr (Ptr (..))

foreign import ccall safe "&golem_latex_import" moduleStart :: Ptr Word8

foreign import ccall safe "&golem_latex_import_end" moduleEnd :: Ptr Word8

-- | The bytes in place: constant memory of the executable, as a literal is.
latexImportModule :: ByteString
latexImportModule = case moduleStart of
  Ptr start -> unsafePackLenLiteral (moduleEnd `minusPtr` moduleStart) start
