{- | Pure memoisation through a lazy trie (docs/adr ADR 0034). A key is
encoded as a list of small non-negative integers; the trie holds, for
every such list, the result as an unevaluated thunk, and only the nodes on
the paths that are looked up are ever built. Laziness does the caching:
looking a key up a second time finds the thunk already evaluated. There is
no mutable state, so the table needs neither IO nor unsafePerformIO, and
threads that look up the same key at once at worst evaluate one pure
thunk twice.
-}
module Golem.Typeset.Memo
  ( memoWith,
    memoCharacters,
    digitLimit,
    textDigits,
    shapingTextKey,
    fromShapingTextKey,
  )
where

import Data.Bits (shiftL, shiftR, (.&.))
import Data.Char (chr, isDigit, ord)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Vector qualified as V
import Golem.Typeset (Shaping (..))

-- | Each digit of a key is below this: 2^24, above every Unicode code point.
digitLimit :: Int
digitLimit = 1 `shiftL` (levels * bitsPerLevel)

bitsPerLevel :: Int
bitsPerLevel = 3

levels :: Int
levels = 8

{- | Eight lazy children for a base-8 node without Vector wrapper overhead
(root ADR 0763). All fields remain lazy so unvisited subtrees are never forced.
-}
data Oct8 a = Oct8 a a a a a a a a

oct8 :: (Int -> a) -> Oct8 a
oct8 f = Oct8 (f 0) (f 1) (f 2) (f 3) (f 4) (f 5) (f 6) (f 7)
{-# INLINE oct8 #-}

oct8At :: Oct8 a -> Int -> a
oct8At (Oct8 x0 x1 x2 x3 x4 x5 x6 x7) = \case
  0 -> x0
  1 -> x1
  2 -> x2
  3 -> x3
  4 -> x4
  5 -> x5
  6 -> x6
  _ -> x7
{-# INLINE oct8At #-}

{- | A complete 8-ary tree of a given depth over the digits, built lazily. Eight
children a node: sixteen took 10 % more memory to set the developer
manual, four 2 % more time than eight.
-}
data Radix a
  = Leaf a
  | Node !(Oct8 (Radix a))

radixDepth :: Int -> (Int -> a) -> Radix a
radixDepth depth f = go depth 0
  where
    go 0 base = Leaf (f base)
    go d base = Node (oct8 (\i -> go (d - 1) ((base `shiftL` bitsPerLevel) + i)))

radixAtDepth :: Int -> Radix a -> Int -> a
radixAtDepth depth r0 n = go ((depth - 1) * bitsPerLevel) r0
  where
    go _ (Leaf a) = a
    go sh (Node o) = go (sh - bitsPerLevel) (oct8At o ((n `shiftR` sh) .&. 7))
{-# INLINE radixAtDepth #-}

{- | Disjoint octal-depth tiers covering @[0, 2^24)@ without leading-zero
chains (root ADR 0763). All tier fields remain lazy so unused tiers are never
evaluated.
-}
data TieredRadix a
  = TieredRadix
      (Radix a) -- tier 0: [0, 8), depth 1
      (Radix a) -- tier 1: [8, 64), depth 2
      (Radix a) -- tier 2: [64, 512), depth 3
      (Radix a) -- tier 3: [512, 4096), depth 4
      (Radix a) -- tier 4: [4096, 32768), depth 5
      (Radix a) -- tier 5: [32768, 262144), depth 6
      (Radix a) -- tier 6: [262144, 2097152), depth 7
      (Radix a) -- tier 7: [2097152, 16777216), depth 8

tieredRadix :: (Int -> a) -> TieredRadix a
tieredRadix f =
  TieredRadix
    (radixDepth 1 f)
    (radixDepth 2 f)
    (radixDepth 3 f)
    (radixDepth 4 f)
    (radixDepth 5 f)
    (radixDepth 6 f)
    (radixDepth 7 f)
    (radixDepth 8 f)

-- | The value of the empty suffix and a child for every next digit.
data Trie a = Trie a (TieredRadix (Trie a))

trie :: ([Int] -> a) -> Trie a
trie f = Trie (f []) (tieredRadix (\d -> trie (f . (d :))))

trieAtOr :: Trie a -> [Int] -> a -> a
trieAtOr (Trie a _) [] _ = a
trieAtOr (Trie _ (TieredRadix t0 t1 t2 t3 t4 t5 t6 t7)) (d : ds) fallback
  | d < 0 = fallback
  | d < 8 = trieAtOr (radixAtDepth 1 t0 d) ds fallback
  | d < 64 = trieAtOr (radixAtDepth 2 t1 d) ds fallback
  | d < 512 = trieAtOr (radixAtDepth 3 t2 d) ds fallback
  | d < 4096 = trieAtOr (radixAtDepth 4 t3 d) ds fallback
  | d < 32768 = trieAtOr (radixAtDepth 5 t4 d) ds fallback
  | d < 262144 = trieAtOr (radixAtDepth 6 t5 d) ds fallback
  | d < 2097152 = trieAtOr (radixAtDepth 7 t6 d) ds fallback
  | d < digitLimit = trieAtOr (radixAtDepth 8 t7 d) ds fallback
  | otherwise = fallback

{- | @memoWith encode decode f@ is @f@, remembering its results. @encode@
must be injective and @decode@ its inverse on what it returns; a key whose
digits are not all in @[0, digitLimit)@ is not remembered, only computed.
The table lives as long as the function returned.
-}
memoWith :: (k -> [Int]) -> ([Int] -> k) -> (k -> v) -> k -> v
memoWith encode decode f = \k -> trieAtOr table (encode k) (f k)
  where
    table = trie (f . decode)

{- | @memoCharacters roles f@ remembers @f@ of a shaping and one character.
The way through the table to the shaping is taken once for the function a
shaping gives; only the character is looked up by that function.
-}
memoCharacters :: [Text] -> ((Shaping, Text) -> v) -> Shaping -> Char -> v
memoCharacters roles f = \s ->
  case descend table (init (key (s, T.empty)) <> [1]) of
    Just (Trie _ (TieredRadix t0 t1 t2 t3 t4 t5 t6 t7)) -> \c ->
      let d = ord c
          Trie v _
            | d < 8 = radixAtDepth 1 t0 d
            | d < 64 = radixAtDepth 2 t1 d
            | d < 512 = radixAtDepth 3 t2 d
            | d < 4096 = radixAtDepth 4 t3 d
            | d < 32768 = radixAtDepth 5 t4 d
            | d < 262144 = radixAtDepth 6 t5 d
            | d < 2097152 = radixAtDepth 7 t6 d
            | otherwise = radixAtDepth 8 t7 d
       in v
    Nothing -> \c -> f (s, T.singleton c)
  where
    key = shapingTextKey roles
    table = trie (f . fromShapingTextKey roles)
    descend t [] = Just t
    descend (Trie _ (TieredRadix t0 t1 t2 t3 t4 t5 t6 t7)) (d : ds)
      | d < 0 = Nothing
      | d < 8 = descend (radixAtDepth 1 t0 d) ds
      | d < 64 = descend (radixAtDepth 2 t1 d) ds
      | d < 512 = descend (radixAtDepth 3 t2 d) ds
      | d < 4096 = descend (radixAtDepth 4 t3 d) ds
      | d < 32768 = descend (radixAtDepth 5 t4 d) ds
      | d < 262144 = descend (radixAtDepth 6 t5 d) ds
      | d < 2097152 = descend (radixAtDepth 7 t6 d) ds
      | d < digitLimit = descend (radixAtDepth 8 t7 d) ds
      | otherwise = Nothing

-- | A text as its length and then its code points: a prefix-free encoding.
textDigits :: Text -> [Int]
textDigits t = T.length t : T.foldr (\c acc -> ord c : acc) [] t

{- | A shaping and a text as digits (docs/adr/0253), given the roles of
the fonts in order. The first digit is four times the number of the role
among them, plus two if vertical, plus one if the characters of both
scripts are Latin. A role that is not among them has the number after
the last one and its name follows as a text. Then come the number of
extra features, each feature ('featureDigits'), and the text. In the
role body without features, the key of one character is four digits.
The font provider uses these keys only for unscoped shaping. Explicit
glyphs and variable-styled ranges select their fonts before shaping.
-}
shapingTextKey :: [Text] -> (Shaping, Text) -> [Int]
shapingTextKey roles = \(shaping, t) ->
  let role = shRole shaping
      vertical = shVertical shaping
      extra = shExtra shaping
      dual = shLatinDual shaping
   in let bits = 2 * fromEnum vertical + fromEnum dual
          named = case Map.lookup role numbers of
            Just n -> [4 * n + bits]
            Nothing -> 4 * other + bits : textDigits role
       in named <> (length extra : concatMap featureDigits extra) <> textDigits t
  where
    numbers = Map.fromList (zip roles [0 ..])
    other = length roles

{- | A feature as digits: an OpenType tag of four ASCII characters, alone
or after + or -, is two digits of fourteen bits, seven a character, with
the sign (1 for +, 2 for -) above the fourteen bits of the first
(docs/adr ADR 0255); a tag with a value, @tag=N@ with N from 0 to 65535,
has the sign 3 and N as a third digit (docs/adr/0268); any
other text is @-(1 + its length)@ and its code points, a key that is
decoded but not remembered.
-}
featureDigits :: Text -> [Int]
featureDigits f = case T.unpack f of
  ['+', a, b, c, d] | ascii [a, b, c, d] -> tag 1 a b c d
  ['-', a, b, c, d] | ascii [a, b, c, d] -> tag 2 a b c d
  [a, b, c, d] | ascii [a, b, c, d] -> tag 0 a b c d
  a : b : c : d : '=' : n
    | ascii [a, b, c, d],
      not (null n),
      length n <= 5,
      all isDigit n,
      -- the text of the value as it reads back: no leading zero
      show (read n :: Int) == n,
      read n <= (65535 :: Int) ->
        tag 3 a b c d <> [read n]
  cs -> negate (1 + length cs) : map ord cs
  where
    ascii = all (\x -> ord x < 128)
    tag s a b c d = [s `shiftL` 14 + pair a b, pair c d]
    pair a b = ord a `shiftL` 7 + ord b

-- | The inverse of 'shapingTextKey' on the keys it gives, with the same roles.
fromShapingTextKey :: [Text] -> [Int] -> (Shaping, Text)
fromShapingTextKey roles = \ds0 ->
  let (h, ds1) = case ds0 of
        (x : rest) -> (x, rest)
        [] -> (0, [])
      vertical = h .&. 2 /= 0
      dual = h .&. 1 /= 0
      (role, ds2) = case names V.!? (h `shiftR` 2) of
        Just r -> (r, ds1)
        Nothing -> takeText ds1
      (n, ds3) = case ds2 of
        (k : rest) -> (k, rest)
        [] -> (0, [])
      (extra, ds4) = takeFeatures n ds3
      (t, _) = takeText ds4
   in (Shaping role vertical extra dual, t)
  where
    names = V.fromList roles
    takeText = \case
      (k : rest) -> let (cs, rest') = splitAt k rest in (T.pack (map chr cs), rest')
      [] -> (T.empty, [])
    takeFeatures k ds
      | k <= 0 = ([], ds)
      | otherwise =
          let (x, ds') = takeFeature ds
              (xs, ds'') = takeFeatures (k - 1) ds'
           in (x : xs, ds'')
    takeFeature = \case
      (a : rest)
        | a < 0 -> let (cs, rest') = splitAt (negate a - 1) rest in (T.pack (map chr cs), rest')
      (a : b : n : rest)
        | a `shiftR` 14 == 3 -> (T.pack (unpair (a .&. 0x3FFF) <> unpair b <> "=" <> show n), rest)
      (a : b : rest) ->
        let sign = case a `shiftR` 14 of
              1 -> "+"
              2 -> "-"
              _ -> ""
         in (T.pack (sign <> unpair (a .&. 0x3FFF) <> unpair b), rest)
      _ -> (T.empty, [])
    unpair x = [chr (x `shiftR` 7), chr (x .&. 0x7F)]
