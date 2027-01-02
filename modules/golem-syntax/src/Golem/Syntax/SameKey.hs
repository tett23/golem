{-# LANGUAGE DefaultSignatures #-}
{-# LANGUAGE DeriveAnyClass #-}
{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE MagicHash #-}
{-# LANGUAGE UndecidableInstances #-}

{- | The comparison of the keys of kept results (root ADR 0898): whether two
values are the same in every field of every constructor. It is apart from
'Eq', which some types write by hand and leave fields out of, as 'SrcSpan'
does the place a filter made a node at.

The instances come from 'Generic'. There is none of functions, so that a
key with a function in it does not compile. Those written by hand, of the
types of the libraries here, are the ones of
@scripts/ci/same-key-instances.txt@, which
@scripts/ci/same-key-instances.sh@ checks.

Those of the types of golem-color, golem-length and golem-numerals are here
too, as these packages depend on no other of golem (root ADR 0474, root ADR
0114, root ADR 0498).
-}
module Golem.Syntax.SameKey
  ( SameKey (..),
    GSameKey,
    sameKey,
  )
where

import Data.ByteString (ByteString)
import Data.Int (Int64)
import Data.IntMap.Strict (IntMap)
import Data.IntMap.Strict qualified as IntMap
import Data.IntSet (IntSet)
import Data.List.NonEmpty (NonEmpty)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Ratio (Ratio)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Void (Void)
import Data.Word (Word8)
import GHC.Exts (isTrue#, reallyUnsafePtrEquality#)
import GHC.Float (castDoubleToWord64)
import GHC.Generics
import Golem.Color (Rgb8)
import Golem.Length (Sp)
import Golem.Numerals.Format (MarkFormat, Piece)
import Golem.Numerals.ListMarkers (ListNumberStyle, NumberFormat)
import Golem.Numerals.Notation (Notation, Rule, Writer)
import Golem.Numerals.Numbering (NoteNumbering, TitlePiece)
import Numeric.Natural (Natural)

class SameKey a where
  -- | Whether two values are the same, looked at field by field: 'sameKey' is for everyone else.
  sameValue :: a -> a -> Bool
  default sameValue :: (Generic a, GSameKey (Rep a)) => a -> a -> Bool
  sameValue a b = gSameKey (from a) (from b)

{- | Whether two values are the same: one value in memory is the same as
itself, and two are compared. The pointers only save the comparison: two
that differ say nothing.
-}
sameKey :: (SameKey a) => a -> a -> Bool
sameKey !a !b = isTrue# (reallyUnsafePtrEquality# a b) || sameValue a b

class GSameKey f where
  gSameKey :: f p -> f p -> Bool

instance GSameKey U1 where
  gSameKey _ _ = True

instance GSameKey V1 where
  gSameKey _ _ = True

instance (GSameKey f) => GSameKey (M1 i c f) where
  gSameKey (M1 a) (M1 b) = gSameKey a b

instance (GSameKey f, GSameKey g) => GSameKey (f :*: g) where
  gSameKey (a :*: b) (a' :*: b') = gSameKey a a' && gSameKey b b'

instance (GSameKey f, GSameKey g) => GSameKey (f :+: g) where
  gSameKey (L1 a) (L1 b) = gSameKey a b
  gSameKey (R1 a) (R1 b) = gSameKey a b
  gSameKey _ _ = False

instance (SameKey a) => GSameKey (K1 i a) where
  gSameKey (K1 a) (K1 b) = sameKey a b

instance SameKey Int where sameValue = (==)

instance SameKey Int64 where sameValue = (==)

instance SameKey Integer where sameValue = (==)

instance SameKey Natural where sameValue = (==)

instance SameKey Word8 where sameValue = (==)

instance SameKey Char where sameValue = (==)

-- | By the bits: 0 and -0 are written in different ways.
instance SameKey Double where sameValue a b = castDoubleToWord64 a == castDoubleToWord64 b

instance SameKey Text where sameValue = (==)

instance SameKey ByteString where sameValue = (==)

instance (Eq a) => SameKey (Ratio a) where sameValue = (==)

deriving anyclass instance SameKey Bool

deriving anyclass instance SameKey ()

deriving anyclass instance SameKey Void

deriving anyclass instance (SameKey a) => SameKey (Maybe a)

deriving anyclass instance (SameKey a, SameKey b) => SameKey (Either a b)

deriving anyclass instance (SameKey a, SameKey b) => SameKey (a, b)

deriving anyclass instance (SameKey a, SameKey b, SameKey c) => SameKey (a, b, c)

deriving anyclass instance (SameKey a, SameKey b, SameKey c, SameKey d) => SameKey (a, b, c, d)

instance (SameKey a) => SameKey [a] where
  sameValue (a : as) (b : bs) = sameKey a b && sameKey as bs
  sameValue [] [] = True
  sameValue _ _ = False

deriving anyclass instance (SameKey a) => SameKey (NonEmpty a)

instance (SameKey k, SameKey a) => SameKey (Map k a) where
  sameValue a b = Map.size a == Map.size b && sameValue (Map.toAscList a) (Map.toAscList b)

instance (SameKey a) => SameKey (Set a) where
  sameValue a b = Set.size a == Set.size b && sameValue (Set.toAscList a) (Set.toAscList b)

instance SameKey IntSet where sameValue = (==)

instance (SameKey a) => SameKey (IntMap a) where
  sameValue a b = IntMap.size a == IntMap.size b && sameValue (IntMap.toAscList a) (IntMap.toAscList b)

deriving anyclass instance SameKey Rgb8

deriving anyclass instance SameKey Sp

deriving anyclass instance SameKey MarkFormat

deriving anyclass instance (SameKey a) => SameKey (Piece a)

deriving anyclass instance SameKey ListNumberStyle

deriving anyclass instance SameKey NumberFormat

deriving anyclass instance SameKey Notation

deriving anyclass instance SameKey Rule

deriving anyclass instance SameKey Writer

deriving anyclass instance SameKey NoteNumbering

deriving anyclass instance SameKey TitlePiece
