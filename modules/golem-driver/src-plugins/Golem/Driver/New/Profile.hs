{- | The ICC profile Japan Color 2011 Coated (root ADR 0829), which
cbits/japan_color_2011_coated.c has in the executable: it is there without a
network and without a file beside the executable.
-}
module Golem.Driver.New.Profile
  ( japanColor2011Coated,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString.Internal (unsafePackLenLiteral)
import Data.Word (Word8)
import Foreign.Ptr (minusPtr)
import GHC.Ptr (Ptr (..))

foreign import ccall safe "&golem_japan_color_2011_coated" profileStart :: Ptr Word8

foreign import ccall safe "&golem_japan_color_2011_coated_end" profileEnd :: Ptr Word8

-- | The bytes of data/icc/JapanColor2011Coated.icc, in place: constant memory of the executable, as a literal is.
japanColor2011Coated :: ByteString
japanColor2011Coated = case profileStart of
  Ptr start -> unsafePackLenLiteral (profileEnd `minusPtr` profileStart) start
