{- | The tables of an sfnt (OpenType or TrueType) font for the tests: read,
changed in place, and the metrics golem-pdf ADR 0019 writes, read from the
tables on their own, so that the tests compare the PDF with values Golem
did not compute. Made in memory, never written to a file. The checksums are
not written again: the font readers Golem uses do not check them.
-}
module Golem.TestSupport.Sfnt
  ( tableRange,
    tableBytes,
    renameTable,
    patchTable,
    setUnitsPerEm,
    unitsPerEm,
    advanceWidth,
    verticalAdvance,
    topSideBearing,
    vorgOrigin,
    glyfYMax,
  )
where

import Data.Bits (shiftL, shiftR, (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Maybe (fromMaybe)

u16 :: ByteString -> Int -> Int
u16 b o = fromIntegral (BS.index b o) `shiftL` 8 .|. fromIntegral (BS.index b (o + 1))

i16 :: ByteString -> Int -> Int
i16 b o = let v = u16 b o in if v >= 0x8000 then v - 0x10000 else v

u32 :: ByteString -> Int -> Int
u32 b o = u16 b o `shiftL` 16 .|. u16 b (o + 2)

-- | The offset of the table record of a tag, in a font that is not a collection.
record :: ByteString -> ByteString -> Maybe Int
record tag font = case [r | k <- [0 .. u16 font 4 - 1], let r = 12 + 16 * k, BS.take 4 (BS.drop r font) == tag] of
  r : _ -> Just r
  [] -> Nothing

-- | The offset and the length of a table.
tableRange :: ByteString -> ByteString -> Maybe (Int, Int)
tableRange tag font = (\r -> (u32 font (r + 8), u32 font (r + 12))) <$> record tag font

tableBytes :: ByteString -> ByteString -> Maybe ByteString
tableBytes tag font = (\(o, n) -> BS.take n (BS.drop o font)) <$> tableRange tag font

-- | The font with the tag of a table record changed, so that readers no longer find the table.
renameTable :: ByteString -> ByteString -> ByteString -> ByteString
renameTable from to font = case record from font of
  Just r -> BS.take r font <> to <> BS.drop (r + 4) font
  Nothing -> font

-- | The font with bytes written over a table from an offset in it.
patchTable :: ByteString -> Int -> ByteString -> ByteString -> ByteString
patchTable tag at bytes font = case tableRange tag font of
  Just (o, _) -> BS.take (o + at) font <> bytes <> BS.drop (o + at + BS.length bytes) font
  Nothing -> font

setUnitsPerEm :: Int -> ByteString -> ByteString
setUnitsPerEm upem = patchTable "head" 18 (BS.pack [fromIntegral (upem `shiftR` 8), fromIntegral upem])

unitsPerEm :: ByteString -> Int
unitsPerEm font = maybe 0 (`u16` 18) (tableBytes "head" font)

-- | The advance width of a glyph by hhea and hmtx.
advanceWidth :: ByteString -> Int -> Maybe Int
advanceWidth font g = do
  hhea <- tableBytes "hhea" font
  hmtx <- tableBytes "hmtx" font
  let n = u16 hhea 34
  Just (u16 hmtx (4 * min g (n - 1)))

-- | The vertical advance of a glyph by vhea and vmtx.
verticalAdvance :: ByteString -> Int -> Maybe Int
verticalAdvance font g = do
  vhea <- tableBytes "vhea" font
  vmtx <- tableBytes "vmtx" font
  let n = u16 vhea 34
  Just (u16 vmtx (4 * min g (n - 1)))

-- | The top side bearing of a glyph by vhea and vmtx.
topSideBearing :: ByteString -> Int -> Maybe Int
topSideBearing font g = do
  vhea <- tableBytes "vhea" font
  vmtx <- tableBytes "vmtx" font
  let n = u16 vhea 34
  Just (if g < n then i16 vmtx (4 * g + 2) else i16 vmtx (4 * n + 2 * (g - n)))

-- | The vertical origin of a glyph by VORG: its record, or the default.
vorgOrigin :: ByteString -> Int -> Maybe Int
vorgOrigin font g = do
  vorg <- tableBytes "VORG" font
  let records = [(u16 vorg (8 + 4 * k), i16 vorg (10 + 4 * k)) | k <- [0 .. u16 vorg 6 - 1]]
  Just (fromMaybe (i16 vorg 4) (lookup g records))

-- | The yMax of the header of a glyph in glyf; 0 for a glyph without an outline.
glyfYMax :: ByteString -> Int -> Maybe Int
glyfYMax font g = do
  hd <- tableBytes "head" font
  loca <- tableBytes "loca" font
  glyf <- tableBytes "glyf" font
  let at k = if i16 hd 50 == 0 then 2 * u16 loca (2 * k) else u32 loca (4 * k)
  Just (if at (g + 1) <= at g then 0 else i16 glyf (at g + 8))
