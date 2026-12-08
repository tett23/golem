{- | The y of the vertical origin of glyphs as golem-pdf ADR 0019 reads it
from the tables of a font, for the position vectors of W2 and DW2: the
vertical origin of VORG when the font has VORG, otherwise the top side
bearing of vmtx added to the top of the glyph's outline. The top of an
outline is the yMax of the glyf header in a TrueType font, and the top of
the control box of the CharString in a CFF font
('Golem.Font.CidKeyed.cffGlyphTop'). A glyph without an outline has the top
0. The tables are those of the first font of a collection, the face
golem-font opens.
-}
module Golem.Font.Vertical
  ( verticalOrigins,
  )
where

import Data.Bits (shiftL, (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Golem.Font.CidKeyed (cffGlyphTop)

u16 :: ByteString -> Int -> Maybe Int
u16 b o
  | o < 0 || o + 2 > BS.length b = Nothing
  | otherwise = Just (fromIntegral (BS.index b o) `shiftL` 8 .|. fromIntegral (BS.index b (o + 1)))

i16 :: ByteString -> Int -> Maybe Int
i16 b o = (\v -> if v >= 0x8000 then v - 0x10000 else v) <$> u16 b o

u32 :: ByteString -> Int -> Maybe Int
u32 b o = (\h l -> h `shiftL` 16 .|. l) <$> u16 b o <*> u16 b (o + 2)

-- | A table of the first font of the file.
table :: ByteString -> ByteString -> Maybe ByteString
table tag file = do
  start <- if BS.take 4 file == "ttcf" then u32 file 12 else Just 0
  n <- u16 file (start + 4)
  case [r | k <- [0 .. n - 1], let r = start + 12 + 16 * k, BS.take 4 (BS.drop r file) == tag] of
    r : _ -> do
      off <- u32 file (r + 8)
      len <- u32 file (r + 12)
      if off + len > BS.length file then Nothing else Just (BS.take len (BS.drop off file))
    [] -> Nothing

{- | The y of the vertical origin of each glyph in font units, by golem-pdf
ADR 0019; Nothing for a font without vhea and vmtx, which keeps the
vertical metrics it had before. A glyph whose top cannot be read (a CFF2
font, a table cut short) is Nothing.
-}
verticalOrigins :: ByteString -> Maybe (Int -> Maybe Rational)
verticalOrigins file = do
  vhea <- table "vhea" file
  vmtx <- table "vmtx" file
  longMetrics <- u16 vhea 34
  let tsb g
        | g < longMetrics = i16 vmtx (4 * g + 2)
        | otherwise = i16 vmtx (4 * longMetrics + 2 * (g - longMetrics))
  Just $ case table "VORG" file of
    Just vorg | Just origin <- vorgOrigins vorg -> \g -> Just (fromIntegral (origin g))
    _ -> \g -> do
      side <- tsb g
      top <- glyphTop g
      Just (fromIntegral side + top)
  where
    glyphTop g = case (table "glyf" file, table "loca" file, table "head" file) of
      (Just glyf, Just loca, Just hd) -> do
        format <- i16 hd 50
        let at k = if format == 0 then (* 2) <$> u16 loca (2 * k) else u32 loca (4 * k)
        from <- at g
        to <- at (g + 1)
        if to <= from then Just 0 else fromIntegral <$> i16 glyf (from + 8)
      _ -> case table "CFF " file of
        Just cff -> fromMaybe 0 <$> cffGlyphTop cff g
        Nothing -> Nothing

-- | The vertical origin of each glyph by a VORG table: its record, or the default.
vorgOrigins :: ByteString -> Maybe (Int -> Int)
vorgOrigins vorg = do
  def <- i16 vorg 4
  n <- u16 vorg 6
  records <- mapM (\k -> (,) <$> u16 vorg (8 + 4 * k) <*> i16 vorg (10 + 4 * k)) [0 .. n - 1]
  let m = Map.fromList records
  Just (\g -> Map.findWithDefault def g m)
