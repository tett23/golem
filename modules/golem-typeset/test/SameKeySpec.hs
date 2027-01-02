{-# LANGUAGE AllowAmbiguousTypes #-}
{-# LANGUAGE DerivingStrategies #-}
{-# LANGUAGE UndecidableInstances #-}
{-# OPTIONS_GHC -freduction-depth=0 #-}

{- | The keys of kept results tell apart any two values that differ in one
field (root ADR 0898 I1). Every type the input of a unit reaches is looked
at: for each field of each constructor, two values that differ in it alone,
and for the constructors, two of different ones. The fields come from
'Generic', so that a field added to a type is looked at without a change
here.
-}
module SameKeySpec (sameKeyTests) where

import Control.Applicative ((<|>))
import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as BC
import Data.Int (Int64)
import Data.IntMap.Strict (IntMap)
import Data.IntMap.Strict qualified as IntMap
import Data.IntSet (IntSet)
import Data.IntSet qualified as IntSet
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Proxy (Proxy (..))
import Data.Ratio (Ratio, (%))
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Typeable (TypeRep, Typeable, typeRep)
import Data.Word (Word8)
import GHC.Generics
import GHC.Natural (Natural)
import Golem.Syntax (SrcSpan)
import Golem.Syntax.SameKey (SameKey (..))
import Golem.Typeset.Flow.Input (UnitInput)
import Golem.Typeset.Flow.Types (Unit)
import Golem.Typeset.Fonts (LoadedFonts (..))
import PlainRunSpec (testFonts)
import Test.Tasty
import Test.Tasty.HUnit

sameKeyTests :: TestTree
sameKeyTests =
  testGroup
    "the comparison of the keys of kept results (root ADR 0898)"
    [ testCase "I1: a value of any type in the input of a unit differs from one that differs in a single field" $ do
        let seen = reach @UnitInput Map.empty
        [(t, place) | (t, r) <- Map.toList seen, place <- rpSame r] @?= []
        -- the operand's only operator, and the unit of the inlines without a place
        [(show t, place) | (t, r) <- Map.toList seen, place <- rpUntold r] @?= [("Expr", "EUnary."), ("InlineF ()", "Ruby.")]
        mapM_ (\t -> assertBool (show t <> " is not reached") (Map.member t seen)) [typeRep (Proxy @Unit), typeRep (Proxy @SrcSpan), typeRep (Proxy @LoadedFonts)],
      testCase "I1: a comparison that leaves a field out is found" $
        rpSame (reach @Careless Map.empty Map.! typeRep (Proxy @Careless)) @?= ["Careless.unread"]
    ]

-- | A type whose comparison forgets a field.
data Careless = Careless {compared :: !Int, unread :: !(Maybe Text)}
  deriving stock (Generic)

instance SameKey Careless where
  sameValue a b = compared a == compared b

-- | What was found of a type: the fields whose change the comparison does not see, and those no two values were made for.
data Report = Report {rpSame :: [String], rpUntold :: [String]}

-- | The types already looked at.
type Seen = Map TypeRep Report

-- | Two values that differ in the place named alone; Nothing when the type of the place has only one value.
type Case a = (String, Maybe (a, a))

{- | The values of a type to compare. The number bounds the depth of a
value, for the types that contain themselves.
-}
class (Typeable a, SameKey a) => Probe a where
  some :: Int -> Maybe a
  two :: Int -> Maybe (a, a)
  cases :: [Case a]
  fields :: Seen -> Seen

instance {-# OVERLAPPABLE #-} (Typeable a, SameKey a, Generic a, GProbe (Rep a)) => Probe a where
  some n = if n <= 0 then Nothing else to <$> gsome (n - 1)
  two n = if n <= 0 then Nothing else both to <$> gtwo (n - 1)
  cases = [(place, both to <$> values) | (place, values) <- gcases]
  fields = gfields @(Rep a)

-- | Every type from one on, each once.
reach :: forall a. (Probe a) => Seen -> Seen
reach seen
  | Map.member name seen = seen
  | otherwise = fields @a (Map.insert name report seen)
  where
    name = typeRep (Proxy @a)
    report =
      Report
        { rpSame = [place | (place, Just (x, y)) <- cases @a, sameValue x y || sameValue y x || not (sameValue x x) || not (sameValue y y)],
          rpUntold = [place | (place, Nothing) <- cases @a]
        }

both :: (a -> b) -> (a, a) -> (b, b)
both f (x, y) = (f x, f y)

-- | The shallowest.
least :: (Int -> Maybe a) -> Maybe a
least f = case [x | n <- [1 .. 16], Just x <- [f n]] of
  x : _ -> Just x
  [] -> Nothing

class GProbe f where
  gsome :: Int -> Maybe (f p)
  gtwo :: Int -> Maybe (f p, f p)
  gcases :: [Case (f p)]
  gfields :: Seen -> Seen

instance GProbe U1 where
  gsome _ = Just U1
  gtwo _ = Nothing
  gcases = []
  gfields = id

instance GProbe V1 where
  gsome _ = Nothing
  gtwo _ = Nothing
  gcases = []
  gfields = id

instance (Probe a) => GProbe (K1 i a) where
  gsome n = K1 <$> some n
  gtwo n = both K1 <$> two n
  gcases = [("", both K1 <$> least two)]
  gfields = reach @a

instance (GProbe f, GProbe g) => GProbe (f :*: g) where
  gsome n = (:*:) <$> gsome n <*> gsome n
  gtwo n = ((\b -> both (:*: b)) <$> gsome n <*> gtwo n) <|> ((\a -> both (a :*:)) <$> gsome n <*> gtwo n)
  gcases = [(place, (\b -> both (:*: b)) <$> least gsome <*> values) | (place, values) <- gcases] <> [(place, (\a -> both (a :*:)) <$> least gsome <*> values) | (place, values) <- gcases]
  gfields = gfields @g . gfields @f

instance (GProbe f, GProbe g) => GProbe (f :+: g) where
  gsome n = (L1 <$> gsome n) <|> (R1 <$> gsome n)
  gtwo n = ((\a b -> (L1 a, R1 b)) <$> gsome n <*> gsome n) <|> (both L1 <$> gtwo n) <|> (both R1 <$> gtwo n)
  gcases =
    [("the constructors", Just (L1 a, R1 b)) | Just a <- [least gsome], Just b <- [least gsome]]
      <> [(place, both L1 <$> values) | (place, values) <- gcases]
      <> [(place, both R1 <$> values) | (place, values) <- gcases]
  gfields = gfields @g . gfields @f

instance (GProbe f) => GProbe (D1 c f) where
  gsome n = M1 <$> gsome n
  gtwo n = both M1 <$> gtwo n
  gcases = [(place, both M1 <$> values) | (place, values) <- gcases]
  gfields = gfields @f

-- | A constructor that no value can be made with (a field of 'Data.Void.Void') has nothing to compare.
instance (Constructor c, GProbe f) => GProbe (C1 c f) where
  gsome n = M1 <$> gsome n
  gtwo n = both M1 <$> gtwo n
  gcases = [(conName (undefined :: C1 c f p) <> "." <> place, both M1 <$> values) | isJust (least (gsome @f)), (place, values) <- gcases]
  gfields = gfields @f

instance (Selector s, GProbe f) => GProbe (S1 s f) where
  gsome n = M1 <$> gsome n
  gtwo n = both M1 <$> gtwo n
  gcases = [(selName (undefined :: S1 s f p) <> place, both M1 <$> values) | (place, values) <- gcases]
  gfields = gfields @f

-- | The fonts are compared by the number of their loading alone.
instance {-# OVERLAPPING #-} Probe LoadedFonts where
  some _ = Just testFonts
  two _ = Just (testFonts, testFonts {lfGeneration = lfGeneration testFonts + 1})
  cases = leaf
  fields = id

leaf :: (Probe a) => [Case a]
leaf = [("", least two)]

instance {-# OVERLAPPING #-} Probe Int where some _ = Just 0; two _ = Just (0, 1); cases = leaf; fields = id

instance {-# OVERLAPPING #-} Probe Int64 where some _ = Just 0; two _ = Just (0, 1); cases = leaf; fields = id

instance {-# OVERLAPPING #-} Probe Integer where some _ = Just 0; two _ = Just (0, 1); cases = leaf; fields = id

instance {-# OVERLAPPING #-} Probe Natural where some _ = Just 0; two _ = Just (0, 1); cases = leaf; fields = id

instance {-# OVERLAPPING #-} Probe Word8 where some _ = Just 0; two _ = Just (0, 1); cases = leaf; fields = id

instance {-# OVERLAPPING #-} Probe Char where some _ = Just 'a'; two _ = Just ('a', 'b'); cases = leaf; fields = id

-- | The two zeros are equal and print apart.
instance {-# OVERLAPPING #-} Probe Double where some _ = Just 0; two _ = Just (0, -0); cases = leaf; fields = id

instance {-# OVERLAPPING #-} Probe Text where some _ = Just ""; two _ = Just ("", "a"); cases = leaf; fields = id

instance {-# OVERLAPPING #-} Probe ByteString where some _ = Just ""; two _ = Just ("", BC.pack "a"); cases = leaf; fields = id

instance {-# OVERLAPPING #-} Probe IntSet where some _ = Just IntSet.empty; two _ = Just (IntSet.empty, IntSet.singleton 0); cases = leaf; fields = id

instance {-# OVERLAPPING #-} (Typeable a, Integral a) => Probe (Ratio a) where
  some _ = Just 1
  two _ = Just (1 % 2, 1 % 3)
  cases = leaf
  fields = id

instance {-# OVERLAPPING #-} (Probe a) => Probe [a] where
  some _ = Just []
  two n = (\x -> ([], [x])) <$> some (n - 1)
  cases = [("the length", least two), ("an element", both (: []) <$> least two)]
  fields = reach @a

instance {-# OVERLAPPING #-} (Probe a, Ord a) => Probe (Set a) where
  some _ = Just Set.empty
  two n = (\x -> (Set.empty, Set.singleton x)) <$> some (n - 1)
  cases = [("the size", least two), ("an element", both Set.singleton <$> least two)]
  fields = reach @a

instance {-# OVERLAPPING #-} (Probe a) => Probe (IntMap a) where
  some _ = Just IntMap.empty
  two n = (\x -> (IntMap.empty, IntMap.singleton 0 x)) <$> some (n - 1)
  cases = [("the size", least two), ("a key", (\x -> both (`IntMap.singleton` x) (0, 1)) <$> least some), ("an element", both (IntMap.singleton 0) <$> least two)]
  fields = reach @a

instance {-# OVERLAPPING #-} (Probe k, Ord k, Probe a) => Probe (Map k a) where
  some _ = Just Map.empty
  two n = (\k x -> (Map.empty, Map.singleton k x)) <$> some (n - 1) <*> some (n - 1)
  cases =
    [ ("the size", least two),
      ("a key", (\x -> both (`Map.singleton` x)) <$> least some <*> least two),
      ("an element", both . Map.singleton <$> least some <*> least two)
    ]
  fields = reach @a . reach @k
