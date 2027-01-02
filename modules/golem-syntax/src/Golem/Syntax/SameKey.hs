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

The types of the packages that do not depend on golem-syntax (golem-color,
golem-geometry, golem-length, golem-numerals and golem-unicode) have no
instance: every type with a 'Generic' and none of its own is compared field
by field, as the derived instances do. A type with neither does not compile.
-}
module Golem.Syntax.SameKey
  ( SameKey (..),
    GSameKey,
    sameKey,
  )
where

import Data.ByteString (ByteString)
import Data.Int (Int32, Int64)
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
import Data.Vector.Unboxed qualified as U
import Data.Void (Void)
import Data.Word (Word16, Word8)
import GHC.Exts (isTrue#, reallyUnsafePtrEquality#)
import GHC.Float (castDoubleToWord64)
import GHC.Generics
import Numeric.Natural (Natural)

class SameKey a where
  -- | Whether two values are the same, looked at field by field: 'sameKey' is for everyone else.
  sameValue :: a -> a -> Bool
  default sameValue :: (Generic a, GSameKey (Rep a)) => a -> a -> Bool
  sameValue a b = gSameKey (from a) (from b)

  {- | Evaluates all that the comparison reads. A key kept for the next build
  is evaluated, so that it holds nothing that only made it (root ADR 0896).
  -}
  forceKey :: a -> ()
  default forceKey :: (Generic a, GSameKey (Rep a)) => a -> ()
  forceKey a = gForceKey (from a)

{- | Whether two values are the same: one value in memory is the same as
itself, and two are compared. The pointers only save the comparison: two
that differ say nothing.
-}
sameKey :: (SameKey a) => a -> a -> Bool
sameKey !a !b = isTrue# (reallyUnsafePtrEquality# a b) || sameValue a b

class GSameKey f where
  gSameKey :: f p -> f p -> Bool
  gForceKey :: f p -> ()

instance GSameKey U1 where
  gSameKey _ _ = True
  gForceKey U1 = ()

instance GSameKey V1 where
  gSameKey _ _ = True
  gForceKey a = a `seq` ()

instance (GSameKey f) => GSameKey (M1 i c f) where
  gSameKey (M1 a) (M1 b) = gSameKey a b
  gForceKey (M1 a) = gForceKey a

instance (GSameKey f, GSameKey g) => GSameKey (f :*: g) where
  gSameKey (a :*: b) (a' :*: b') = gSameKey a a' && gSameKey b b'
  gForceKey (a :*: b) = gForceKey a `seq` gForceKey b

instance (GSameKey f, GSameKey g) => GSameKey (f :+: g) where
  gSameKey (L1 a) (L1 b) = gSameKey a b
  gSameKey (R1 a) (R1 b) = gSameKey a b
  gSameKey _ _ = False
  gForceKey (L1 a) = gForceKey a
  gForceKey (R1 a) = gForceKey a

instance (SameKey a) => GSameKey (K1 i a) where
  gSameKey (K1 a) (K1 b) = sameKey a b
  gForceKey (K1 a) = forceKey a

-- | Every other type, by its fields: what an instance derived for it would be.
instance {-# OVERLAPPABLE #-} (Generic a, GSameKey (Rep a)) => SameKey a

instance SameKey Int where
  sameValue = (==)
  forceKey a = a `seq` ()

instance SameKey Int64 where
  sameValue = (==)
  forceKey a = a `seq` ()

instance SameKey Integer where
  sameValue = (==)
  forceKey a = a `seq` ()

instance SameKey Natural where
  sameValue = (==)
  forceKey a = a `seq` ()

instance SameKey Word8 where
  sameValue = (==)
  forceKey a = a `seq` ()

instance SameKey Char where
  sameValue = (==)
  forceKey a = a `seq` ()

-- | By the bits: 0 and -0 are written in different ways.
instance SameKey Double where
  sameValue a b = castDoubleToWord64 a == castDoubleToWord64 b
  forceKey a = a `seq` ()

instance SameKey Text where
  sameValue = (==)
  forceKey a = a `seq` ()

instance SameKey ByteString where
  sameValue = (==)
  forceKey a = a `seq` ()

instance (Eq a) => SameKey (Ratio a) where
  sameValue = (==)
  forceKey a = a `seq` ()

deriving anyclass instance SameKey Bool

deriving anyclass instance SameKey ()

deriving anyclass instance SameKey Void

deriving anyclass instance (SameKey a) => SameKey (Maybe a)

deriving anyclass instance (SameKey a, SameKey b) => SameKey (Either a b)

deriving anyclass instance (SameKey a, SameKey b) => SameKey (a, b)

deriving anyclass instance (SameKey a, SameKey b, SameKey c) => SameKey (a, b, c)

deriving anyclass instance (SameKey a, SameKey b, SameKey c, SameKey d) => SameKey (a, b, c, d)

deriving anyclass instance (SameKey a, SameKey b, SameKey c, SameKey d, SameKey e) => SameKey (a, b, c, d, e)

instance (SameKey a) => SameKey [a] where
  sameValue (a : as) (b : bs) = sameKey a b && sameKey as bs
  sameValue [] [] = True
  sameValue _ _ = False
  forceKey = foldr (\a rest -> forceKey a `seq` rest) ()

deriving anyclass instance (SameKey a) => SameKey (NonEmpty a)

instance (SameKey k, SameKey a) => SameKey (Map k a) where
  sameValue a b = Map.size a == Map.size b && sameValue (Map.toAscList a) (Map.toAscList b)
  forceKey = forceKey . Map.toAscList

instance (SameKey a) => SameKey (Set a) where
  sameValue a b = Set.size a == Set.size b && sameValue (Set.toAscList a) (Set.toAscList b)
  forceKey = forceKey . Set.toAscList

instance SameKey IntSet where
  sameValue = (==)
  forceKey a = a `seq` ()

instance (SameKey a) => SameKey (IntMap a) where
  sameValue a b = IntMap.size a == IntMap.size b && sameValue (IntMap.toAscList a) (IntMap.toAscList b)
  forceKey = forceKey . IntMap.toAscList

instance SameKey (U.Vector Word8) where
  sameValue = (==)
  forceKey a = a `seq` ()

instance SameKey (U.Vector Word16) where
  sameValue = (==)
  forceKey a = a `seq` ()

instance SameKey (U.Vector Int32) where
  sameValue = (==)
  forceKey a = a `seq` ()
