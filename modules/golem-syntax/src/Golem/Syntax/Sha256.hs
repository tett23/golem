{- | SHA-256 (FIPS 180-4), reimplemented instead of adding a dependency.

A build hashes megabytes (the PDF, the inputs), so the rounds run on
unboxed values. The 32-bit words of the algorithm are kept in the low half
of a 'Word64': a sum is cut to 32 bits once, when it is kept ('low'), and a
rotation is a shift of the word written twice ('twice').
-}
module Golem.Syntax.Sha256
  ( sha256,
  )
where

import Control.Monad.ST (ST, runST)
import Data.Array.Base (unsafeAt, unsafeRead, unsafeWrite)
import Data.Array.ST (STUArray, newArray_)
import Data.Array.Unboxed (UArray, listArray)
import Data.Bits (unsafeShiftL, unsafeShiftR, xor, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Unsafe qualified as BU
import Data.Word (Word64)

k :: UArray Int Word64
k =
  listArray
    (0, 63)
    [ 0x428a2f98,
      0x71374491,
      0xb5c0fbcf,
      0xe9b5dba5,
      0x3956c25b,
      0x59f111f1,
      0x923f82a4,
      0xab1c5ed5,
      0xd807aa98,
      0x12835b01,
      0x243185be,
      0x550c7dc3,
      0x72be5d74,
      0x80deb1fe,
      0x9bdc06a7,
      0xc19bf174,
      0xe49b69c1,
      0xefbe4786,
      0x0fc19dc6,
      0x240ca1cc,
      0x2de92c6f,
      0x4a7484aa,
      0x5cb0a9dc,
      0x76f988da,
      0x983e5152,
      0xa831c66d,
      0xb00327c8,
      0xbf597fc7,
      0xc6e00bf3,
      0xd5a79147,
      0x06ca6351,
      0x14292967,
      0x27b70a85,
      0x2e1b2138,
      0x4d2c6dfc,
      0x53380d13,
      0x650a7354,
      0x766a0abb,
      0x81c2c92e,
      0x92722c85,
      0xa2bfe8a1,
      0xa81a664b,
      0xc24b8b70,
      0xc76c51a3,
      0xd192e819,
      0xd6990624,
      0xf40e3585,
      0x106aa070,
      0x19a4c116,
      0x1e376c08,
      0x2748774c,
      0x34b0bcb5,
      0x391c0cb3,
      0x4ed8aa4a,
      0x5b9cca4f,
      0x682e6ff3,
      0x748f82ee,
      0x78a5636f,
      0x84c87814,
      0x8cc70208,
      0x90befffa,
      0xa4506ceb,
      0xbef9a3f7,
      0xc67178f2
    ]

-- | The eight working variables, strict, so that no thunks pile up across the blocks of a large input.
data State = State !Word64 !Word64 !Word64 !Word64 !Word64 !Word64 !Word64 !Word64

h0 :: State
h0 = State 0x6a09e667 0xbb67ae85 0x3c6ef372 0xa54ff53a 0x510e527f 0x9b05688c 0x1f83d9ab 0x5be0cd19

{- | The last bytes of the message (fewer than 64) with the padding: the
full blocks before them are read from the message itself, not copied.
-}
padTail :: Int -> ByteString -> ByteString
padTail total rest =
  let bitLen = fromIntegral total * 8 :: Word64
      zeros = (55 - BS.length rest) `mod` 64
   in BS.concat [rest, BS.singleton 0x80, BS.replicate zeros 0, BS.pack [fromIntegral (bitLen `unsafeShiftR` (8 * i)) | i <- [7, 6 .. 0]]]

-- | The big-endian word at a byte offset, which must leave four bytes.
word :: ByteString -> Int -> Word64
word b i = (at 0 `unsafeShiftL` 24) .|. (at 1 `unsafeShiftL` 16) .|. (at 2 `unsafeShiftL` 8) .|. at 3
  where
    at j = fromIntegral (BU.unsafeIndex b (i + j))
{-# INLINE word #-}

-- | The low 32 bits.
low :: Word64 -> Word64
low x = x .&. 0xffffffff
{-# INLINE low #-}

-- | A 32-bit word in both halves: the low half of a shift to the right by n < 32 is the rotation by n.
twice :: Word64 -> Word64
twice x = x .|. (x `unsafeShiftL` 32)
{-# INLINE twice #-}

-- | The 64 words of the message schedule of the block at a byte offset, which must leave 64 bytes.
schedule :: forall s. STUArray s Int Word64 -> ByteString -> Int -> ST s ()
schedule !w !msg !off = load 0
  where
    load :: Int -> ST s ()
    load i
      | i < 16 = unsafeWrite w i (word msg (off + 4 * i)) >> load (i + 1)
      | otherwise = do
          w0 <- unsafeRead w 0
          w14 <- unsafeRead w 14
          w15 <- unsafeRead w 15
          expand 16 w0 w14 w15
    -- the words at i - 16, i - 2 and i - 1 are passed on, not read again
    expand :: Int -> Word64 -> Word64 -> Word64 -> ST s ()
    expand !i !w16 !w2 !w1
      | i == 64 = pure ()
      | otherwise = do
          w15 <- unsafeRead w (i - 15)
          w7 <- unsafeRead w (i - 7)
          let y15 = twice w15
              y2 = twice w2
              s0 = (y15 `unsafeShiftR` 7) `xor` (y15 `unsafeShiftR` 18) `xor` (w15 `unsafeShiftR` 3)
              s1 = (y2 `unsafeShiftR` 17) `xor` (y2 `unsafeShiftR` 19) `xor` (w2 `unsafeShiftR` 10)
              wi = low (s1 + w7 + s0 + w16)
          unsafeWrite w i wi
          expand (i + 1) w15 w1 wi

{- | The 64 rounds of a block with its schedule. Eight rounds are written
out, so that the variables change their names instead of their places.
-}
block :: forall s. STUArray s Int Word64 -> State -> ST s State
block !w (State a0 b0 c0 d0 e0 f0 g0 h0') = go 0 a0 b0 c0 d0 e0 f0 g0 h0'
  where
    go :: Int -> Word64 -> Word64 -> Word64 -> Word64 -> Word64 -> Word64 -> Word64 -> Word64 -> ST s State
    go !i !a !b !c !d !e !f !g !h
      | i == 64 = pure (State (low (a0 + a)) (low (b0 + b)) (low (c0 + c)) (low (d0 + d)) (low (e0 + e)) (low (f0 + f)) (low (g0 + g)) (low (h0' + h)))
      | otherwise =
          step i a b c d e f g h $ \d1 h1 ->
            step (i + 1) h1 a b c d1 e f g $ \c1 g1 ->
              step (i + 2) g1 h1 a b c1 d1 e f $ \b1 f1 ->
                step (i + 3) f1 g1 h1 a b1 c1 d1 e $ \a1 e1 ->
                  step (i + 4) e1 f1 g1 h1 a1 b1 c1 d1 $ \h2 d2 ->
                    step (i + 5) d2 e1 f1 g1 h2 a1 b1 c1 $ \g2 c2 ->
                      step (i + 6) c2 d2 e1 f1 g2 h2 a1 b1 $ \f2 b2 ->
                        step (i + 7) b2 c2 d2 e1 f2 g2 h2 a1 $ \e2 a2 ->
                          go (i + 8) a2 b2 c2 d2 e2 f2 g2 h2
    -- a round: the two variables it changes, d and h, go to the rest
    step :: Int -> Word64 -> Word64 -> Word64 -> Word64 -> Word64 -> Word64 -> Word64 -> Word64 -> (Word64 -> Word64 -> ST s r) -> ST s r
    step i a b c d e f g h next = do
      wi <- unsafeRead w i
      let ya = twice a
          ye = twice e
          s1 = (ye `unsafeShiftR` 6) `xor` (ye `unsafeShiftR` 11) `xor` (ye `unsafeShiftR` 25)
          ch = g `xor` (e .&. (f `xor` g))
          !t1 = h + s1 + ch + unsafeAt k i + wi
          s0 = (ya `unsafeShiftR` 2) `xor` (ya `unsafeShiftR` 13) `xor` (ya `unsafeShiftR` 22)
          maj = b `xor` ((a `xor` b) .&. (b `xor` c))
          !d' = low (d + t1)
          !h' = low (t1 + s0 + maj)
      next d' h'
    {-# INLINE step #-}

-- | The state after the full blocks of a message; the bytes after them are not read.
blocks :: STUArray s Int Word64 -> ByteString -> State -> ST s State
blocks !w !msg = go 0
  where
    go !off !s
      | off > BS.length msg - 64 = pure s
      | otherwise = schedule w msg off >> block w s >>= go (off + 64)

sha256 :: ByteString -> ByteString
sha256 msg =
  let len = BS.length msg
      State a b c d e f g h = runST $ do
        w <- newArray_ (0, 63)
        blocks w msg h0 >>= blocks w (padTail len (BS.drop (len - len `mod` 64) msg))
   in BS.pack [fromIntegral (x `unsafeShiftR` s) | x <- [a, b, c, d, e, f, g, h], s <- [24, 16, 8, 0]]
