{- | The references of an embedded CFF table stay inside the table (Golem
ADR 0357, I1).

The fixtures are the CFF tables of Source Sans Pro (a name-keyed font) and
of the subset of Source Han Sans (a CID-keyed font with an FDArray and an
FDSelect). In both, the last byte of the table belongs to an INDEX that the
check reads, so cutting the declared length by any amount leaves a used
reference outside the table. The small tables built here call subroutines
with computed numbers.
-}
module CffSpec (cffTests, cidKeyedTests, randomCffTests, seacTests, subroutineTests) where

import Control.Monad (forM_)
import Data.Bits (shiftR)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Int (Int32)
import Data.IntSet qualified as IntSet
import Data.Maybe (fromMaybe)
import Data.Word (Word8)
import Golem.Font (GlyphOutline (..), OutlineSegment (..), fontUnitsPerEm, glyphOutline, loadFont)
import Golem.Font.Cff
import Golem.Font.CidKeyed (CidKeyedError (..), cffGlyphTop, cidKeyedCff, seacComponents)
import Hedgehog (forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testPropertyNamed)

cffTests :: (ByteString, Int) -> (ByteString, Int) -> (ByteString, Int) -> TestTree
cffTests (sansFile, sansGlyphs) (hanFile, hanGlyphs) (notoFile, notoGlyphs) =
  testGroup
    "CFF references within the table (Golem ADR 0357)"
    [ testPropertyNamed "ADR 0357 I1: inv1_validate_embedded_cff_property" "inv1_validate_embedded_cff_property" $ property $ do
        (file, n) <- forAll (Gen.element [(sansFile, sansGlyphs), (hanFile, hanGlyphs)])
        let cff = table file
        gids <- forAll (Gen.list (Range.linear 0 12) (Gen.int (Range.linear 0 (n - 1))))
        cut <- forAll (Gen.int (Range.linear 0 (BS.length cff - 1)))
        -- a used reference ends past the declared length: rejected
        tableCheck (BS.take cut cff) gids === CffOutOfTable
        -- every reference ends within it: accepted, whatever follows the table
        tableCheck cff gids === CffInTable
        tableCheck (cff <> BS.replicate 7 0) gids === CffInTable,
      testCase "ADR 0357 I1: inv1_validate_embedded_cff_case_1" $ do
        -- every glyph of both fonts: the table ends where its last INDEX does
        tableCheck (table sansFile) [0 .. sansGlyphs - 1] @?= CffInTable
        tableCheck (table hanFile) [0 .. hanGlyphs - 1] @?= CffInTable
        referencesCheck sansFile [0 .. sansGlyphs - 1] @?= CffInTable,
      testCase "ADR 0357 I1: every glyph of a whole Japanese font is within its table" $
        referencesCheck notoFile [0 .. notoGlyphs - 1] @?= CffInTable,
      testCase "ADR 0357 I1: inv1_validate_embedded_cff_case_2" $ do
        let short f = BS.take (BS.length (table f) - 1) (table f)
        tableCheck (short sansFile) [0] @?= CffOutOfTable
        tableCheck (short hanFile) [0] @?= CffOutOfTable,
      testCase "ADR 0357 I1: the table of the first font of a collection" $ do
        sfntCffTable (asCollection sansFile) @?= sfntCffTable sansFile
        fmap BS.length (sfntCffTable sansFile) @?= Just 114180,
      testCase "ADR 0357 I1: a font without a CFF table is left to the other checks" $
        referencesCheck "not a font" [0] @?= CffInTable,
      testCase "ADR 0357 I1: a subroutine number computed by arithmetic is followed" $ do
        -- -110 + 3 = -107: local subroutine 0 with the bias 107
        tableCheck (synthetic [[251, 2, 142, 12, 10, 10, 14]] [[11]] []) [0] @?= CffInTable
        -- -110 + 4 = -106: local subroutine 1 of a one-entry INDEX
        tableCheck (synthetic [[251, 2, 143, 12, 10, 10, 14]] [[11]] []) [0] @?= CffOutOfTable,
      testCase "ADR 0357 I1: global subroutines and nested calls" $ do
        -- the global subroutine 0 calls the local subroutine 0
        tableCheck (synthetic [[32, 29, 14]] [[11]] [[32, 10, 11]]) [0] @?= CffInTable
        -- the global subroutine 0 calls the local subroutine 1, which is missing
        tableCheck (synthetic [[32, 29, 14]] [[11]] [[33, 10, 11]]) [0] @?= CffOutOfTable,
      testCase "ADR 0357 I1: a malformed CharString that reads no offset is not G08107" $ do
        -- callsubr on an empty stack, and an add with one operand
        tableCheck (synthetic [[10, 14]] [[11]] []) [0] @?= CffInTable
        tableCheck (synthetic [[139, 12, 10, 10, 14]] [[11]] []) [0] @?= CffInTable,
      testCase "ADR 0357 I1: only the used glyphs are followed" $ do
        let cff = synthetic [[14], [33, 10, 14]] [[11]] []
        tableCheck cff [0] @?= CffInTable
        tableCheck cff [0, 1] @?= CffOutOfTable,
      testCase "ADR 0357 I1: a glyph beyond the CharStrings INDEX" $
        tableCheck (synthetic [[14]] [[11]] []) [0, 1] @?= CffOutOfTable,
      testCase "ADR 0357 I1: a 32-bit offset past the table, on 32-bit and 64-bit Int alike" $ do
        let cff = synthetic [[14]] [[11]] []
            -- the CharStrings offset of the Top DICT: the four bytes after the 29 at 27
            withOffset v = BS.take 28 cff <> BS.pack v <> BS.drop 32 cff
        BS.index cff 27 @?= 29
        tableCheck (withOffset [0x7f, 0xff, 0xff, 0xff]) [0] @?= CffOutOfTable
        tableCheck (withOffset [0xff, 0xff, 0xff, 0xff]) [0] @?= CffOutOfTable,
      testCase "ADR 0357 I1: a Private DICT past the table" $ do
        let cff = synthetic [[14]] [] []
        -- without local subroutines the Private DICT is the end of the table
        tableCheck cff [0] @?= CffInTable
        tableCheck (BS.take (BS.length cff - 1) cff) [0] @?= CffOutOfTable
    ]
  where
    table f = fromMaybe (error "no CFF table") (sfntCffTable f)

-- | Whether the used references of a bare CFF table stay inside it (Golem ADR 0357).
tableCheck :: ByteString -> [Int] -> CffCheck
tableCheck t = cffCheck . checkCffTable t

-- | 'tableCheck' on the CFF table of a font file.
referencesCheck :: ByteString -> [Int] -> CffCheck
referencesCheck f = cffCheck . checkCffReferences f

{- | The references of the values of random checked over every value it may
take (Golem ADR 0390, I5 to I7). The glyph 0 of each table is checked:
G08107 is 'CffOutOfTable', and G08108 is the glyph in 'cffUnverifiable'.
With c local subroutines the bias b is 107, a number v written in a
CharString is in the INDEX when 0 <= v + b < c, and n = c - b - 1 is the
largest number that may be written.
-}
randomCffTests :: TestTree
randomCffTests =
  testGroup
    "CFF references over every value of random (Golem ADR 0390)"
    [ testCase "ADR 0390 I5, I6: random k mul callsubr is G08107 exactly when k > n" $
        sequence_
          [ assertEqual (show (c, k)) (if k > c - 108 then out else clean) (verdict (synthetic [randomCall k] (returns c) []))
          | c <- [100 .. 116],
            k <- [0 .. 12]
          ],
      testCase "ADR 0390 I5: a glyph without random is as before" $
        verdict (synthetic [[139, 139, 21, 14]] (returns 1) []) @?= clean,
      testCase "ADR 0390 I5: random that reaches no number" $
        verdict (synthetic [[12, 23, 12, 23, 21, 14]] (returns 1) []) @?= clean,
      testCase "ADR 0390 I5: k less than n" $
        verdict (synthetic [randomCall 11] (returns 120) []) @?= clean,
      testCase "ADR 0390 I5: k exactly n" $
        verdict (synthetic [randomCall 12] (returns 120) []) @?= clean,
      testCase "ADR 0390 I6: k one more than n" $
        verdict (synthetic [randomCall 13] (returns 120) []) @?= out,
      testCase "ADR 0390 I6: only one branch of an ifelse chosen by random calls past the INDEX" $ do
        -- 0 600 random 0.5 ifelse callsubr endchar: subroutines 107 and 707
        verdict (synthetic [[139, 248, 236, 12, 23] <> half <> [12, 22, 10, 14]] (returns 108) []) @?= out
        -- 0 0 random 0.5 ifelse callsubr endchar: both branches call 107
        verdict (synthetic [[139, 139, 12, 23] <> half <> [12, 22, 10, 14]] (returns 108) []) @?= clean,
      testCase "ADR 0390 I5: two subroutines chosen by an interval declare different stems, and each branch reads its hintmask" $ do
        verdict (synthetic [stemsGlyph] (stemsLocals 2 3) []) @?= clean
        -- the same with the numbers swapped: each branch read right calls past the INDEX
        verdict (synthetic [stemsGlyph] (stemsLocals 3 2) []) @?= out,
      testCase "ADR 0390 I5, I7: the operators of all the branches add up to exactly the limit" $
        -- 0 0 1 random 0.5 ifelse: 6 before the two branches, then 2 + 2 * 24997 + 1 in each
        verdict (synthetic [[139, 139, 140, 12, 23] <> half <> [12, 22, 12, 18, 12, 18] <> pushDrops 24997 <> [14]] [] []) @?= clean,
      testCase "ADR 0390 I7, I9: the operators of all the branches add up to one more than the limit" $
        -- 0 1 random 0.5 ifelse: 5 before the two branches, then 1 + 2 * 24998 + 1 in each
        verdict (synthetic [[139, 140, 12, 23] <> half <> [12, 22, 12, 18] <> pushDrops 24998 <> [14]] [] []) @?= unverifiable,
      testCase "ADR 0390 I7: a glyph without random at exactly the limit" $
        verdict (synthetic [pushDrops 49999 <> [139, 14]] [] []) @?= clean,
      testCase "ADR 0390 I7, I9: a glyph without random one over the limit, the 100001st an endchar" $
        verdict (synthetic [pushDrops 49999 <> [139, 139, 14]] [] []) @?= unverifiable,
      testCase "ADR 0390 I7: a b random random ifelse repeated: 7 * 2^r - 6 operators, G08108 from r = 14" $
        sequence_
          [ assertEqual (show r) (if 7 * 2 ^ r - 6 > (100000 :: Int) then unverifiable else clean) (verdict (synthetic [concat (replicate r [139, 140, 12, 23, 12, 23, 12, 22, 12, 18]) <> [14]] [] []))
          | r <- [0 .. 15 :: Int]
          ],
      testCase "ADR 0390 I6: 1 random div callsubr" $
        verdict (synthetic [[140, 12, 23, 12, 12, 10, 14]] (returns 2000) []) @?= out,
      testCase "ADR 0390 I7, I9: dividing by random 0.5 sub" $
        verdict (synthetic [[140, 12, 23] <> half <> [12, 11, 12, 12, 12, 18, 14]] [] []) @?= unverifiable,
      testCase "ADR 0390 I7, I9: random 0.5 sub sqrt" $
        verdict (synthetic [[12, 23] <> half <> [12, 11, 12, 26, 12, 18, 14]] [] []) @?= unverifiable,
      testCase "ADR 0390 I5: random 3 mul index with five values on the stack follows the positions 0 to 3" $
        -- the value at position p is 600 (subroutine 707, past the INDEX), the
        -- others 0; hstem clears the five values before endchar, which would
        -- read them as a width and a seac (root ADR 0420)
        sequence_
          [ assertEqual (show p) (if p <= 3 then out else clean) (verdict (synthetic [concat [if q == p then [248, 236] else [139] | q <- [4, 3, 2, 1, 0 :: Int]] <> [12, 23, 142, 12, 24, 12, 29, 10, 1, 14]] (returns 108) []))
          | p <- [0 .. 4 :: Int]
          ],
      testCase "ADR 0390 I7: random 4 mul index with four values on the stack goes past its depth" $
        verdict (synthetic [[139, 139, 139, 139, 12, 23, 143, 12, 24, 12, 29, 10, 14]] (returns 108) []) @?= unverifiable,
      testCase "ADR 0390 I5: the glyphs that run random are told" $
        cffRandom (checkCffTable (synthetic [[14], [12, 23, 12, 18, 14]] [] []) [0, 1]) @?= [1]
    ]
  where
    verdict t = let r = checkCffTable t [0] in (cffCheck r, cffUnverifiable r)
    clean = (CffInTable, [])
    out = (CffOutOfTable, [])
    unverifiable = (CffInTable, [0])
    -- 0.5 as a 16.16 number
    half = [255, 0, 0, 0x80, 0]
    -- random k mul callsubr endchar, k from 0 to 107
    randomCall :: Int -> [Word8]
    randomCall k = [12, 23, fromIntegral (k + 139), 12, 24, 10, 14]
    returns :: Int -> [[Word8]]
    returns c = replicate c [11]
    -- push 0 and drop it, n times: 2 operators each
    pushDrops n = concat (replicate n [139, 12, 18])
    {- random 1 mul callsubr calls subroutine 107, which declares one stem,
    or subroutine 108, which declares nine. Each puts the number mine (2:
    subroutine 109, a return; 3: past the INDEX) where its own hintmask
    reads it, and the number other where the other reads it: hintmask is one
    byte after one stem and two after nine, and 247 139 is the number 247,
    or the byte of a mask and then 0. The glyph then calls what it got -}
    stemsGlyph = [12, 23, 140, 12, 24, 10, 19, 0xff, 247, 139, 12, 21, 10, 14]
    stemsLocals :: Int -> Int -> [[Word8]]
    stemsLocals mine other =
      let n v = fromIntegral (v + 139)
       in returns 107
            <> [ [139, 149, 1, n mine, 247, 139, 12, 20, n other, 139, 12, 20, 11],
                 concat (replicate 9 [139, 149]) <> [1, n other, 247, 139, 12, 20, n mine, 139, 12, 20, 11],
                 [11]
               ]

{- | The components of a seac checked as the glyphs used (root ADR 0420).

The fonts are Source Sans Pro (name-keyed) and the subset of Source Han
Sans (CID-keyed), with CharStrings rewritten in place. The glyph used is b
(glyph 29, 56 bytes) of Source Sans Pro, rewritten to a seac; its base
character A (code 65 of StandardEncoding, glyph 2) and its accent grave
(code 193, glyph 1804) are rewritten for the rows of the components. The
font has 611 local subroutines: the bias is 107, and 503 is the largest
number a CharString may call.
-}
seacTests :: (ByteString, Int) -> (ByteString, Int) -> (ByteString, Int) -> TestTree
seacTests (sans, sansGlyphs) (han, hanGlyphs) (noto, notoGlyphs) =
  testGroup
    "the seac components of embedded CFF (root ADR 0420)"
    [ testCase "root ADR 0420 I1, I3: a seac whose components are right is accepted" $ do
        verdict (used (seac 65 193) sans) @?= clean
        -- with the width before the arguments, and the width alone
        verdict (used (num 200 <> seac 65 193) sans) @?= clean
        verdict (used (num 200 <> [14]) sans) @?= clean,
      testCase "root ADR 0420 I1: the CharString of the base component ends exactly at the end of the table, or one byte past it" $ do
        verdict (charStringEnd 45452 79245 (used (seac 65 193) sans)) @?= clean
        verdict (charStringEnd 45452 79246 (used (seac 65 193) sans)) @?= out
        -- without the seac the component is not used, so not followed
        verdict (charStringEnd 45452 79246 sans) @?= clean,
      testCase "root ADR 0420 I1: the CharString of the accent component ends past the table" $
        verdict (charStringEnd 50858 79246 (used (seac 65 193) sans)) @?= out,
      testCase "root ADR 0420 I1: the base component calls the last local subroutine, or one past it" $ do
        verdict (base (call 503) (used (seac 65 193) sans)) @?= clean
        verdict (base (call 504) (used (seac 65 193) sans)) @?= out,
      testCase "root ADR 0420 I1: the accent component calls the last local subroutine, or one past it" $ do
        verdict (accent (call 503 <> [14]) (used (seac 65 193) sans)) @?= clean
        verdict (accent (call 504 <> [14]) (used (seac 65 193) sans)) @?= out,
      testCase "root ADR 0420 I1: a subroutine of the accent component divides by an interval holding 0" $
        -- the local subroutine 503: 1 random 0.5 sub div drop return
        verdict (subroutine503 brokenDivision (accent (call 503 <> [14]) (used (seac 65 193) sans))) @?= (CffInTable, [29], []),
      testCase "root ADR 0420 I2: bchar 256 or -1, or not an integer, is G08114; 255 is a code of no character" $ do
        verdict (used (seac 256 193) sans) @?= wrong SeacArguments
        verdict (used (seac (-1) 193) sans) @?= wrong SeacArguments
        -- 0 0 131 2 div 193 endchar: bchar 65.5
        verdict (used (num 0 <> num 0 <> num 131 <> num 2 <> [12, 12] <> num 193 <> [14]) sans) @?= wrong SeacArguments
        verdict (used (seac 255 193) sans) @?= wrong SeacMissingComponent
        verdict (used (seac 65 256) sans) @?= wrong SeacArguments,
      testCase "root ADR 0420 I2: arguments besides the width other than 0 or 4 are G08114" $ do
        -- 2, 3 (a width and 2) and 6 arguments
        verdict (used (num 65 <> num 193 <> [14]) sans) @?= wrong SeacArguments
        verdict (used (num 200 <> num 65 <> num 193 <> [14]) sans) @?= wrong SeacArguments
        verdict (used (num 0 <> num 0 <> seac 65 193) sans) @?= wrong SeacArguments,
      testCase "root ADR 0420 I2: bchar 0, a code of no character in StandardEncoding, is G08115" $
        verdict (used (seac 0 193) sans) @?= wrong SeacMissingComponent,
      testCase "root ADR 0420 I2: an achar whose character the charset has not is G08115" $
        -- code 166 is florin (SID 101), which the font has not
        verdict (used (seac 65 166) sans) @?= wrong SeacMissingComponent,
      testCase "root ADR 0420 I2: a component that is a seac itself is G08116" $ do
        verdict (accent (seac 65 66) (used (seac 65 193) sans)) @?= wrong SeacNested
        -- a component with the width alone is not a seac
        verdict (accent (num 200 <> [14]) (used (seac 65 193) sans)) @?= clean,
      testCase "root ADR 0420 I2: a seac in a CID-keyed font is G08117" $ do
        -- glyph 503 (あ) of the subset of Source Han Sans, 151 bytes
        BS.take 3 (BS.drop 153634 han) @?= BS.pack [75, 10, 248]
        let cid program = checkCffReferences (patch 153634 151 14 program han) [503]
        cffSeac (cid (seac 65 66)) @?= [(503, SeacCidKeyed)]
        cffSeac (cid (num 65 <> num 66 <> [14])) @?= [(503, SeacArguments)]
        cffSeac (cid (num 200 <> [14])) @?= [],
      testCase "root ADR 0420 I1: a bchar from random whose components are all right is accepted" $ do
        -- 0 0 random 64 add 193 endchar: bchar in (64, 65], the codes 64 (at) and 65 (A)
        let r = checkCffReferences (used (num 0 <> num 0 <> [12, 23] <> num 64 <> [12, 10] <> num 193 <> [14]) sans) [29]
        (cffCheck r, cffUnverifiable r, cffSeac r, cffRandom r) @?= (CffInTable, [], [], [29]),
      testCase "root ADR 0420 I2: a bchar from random is checked over every value it may take" $ do
        -- random 192 add: the codes 192 (no character) and 193
        verdict (used (num 0 <> num 0 <> [12, 23] <> num 192 <> [12, 10] <> num 193 <> [14]) sans) @?= wrong SeacMissingComponent
        -- random 256 mul: the codes 0 to 256, past 255
        verdict (used (num 0 <> num 0 <> [12, 23] <> num 256 <> [12, 24] <> num 193 <> [14]) sans) @?= wrong SeacArguments
        -- the accent of base A in every branch: 1 random div, an interval to infinity, cannot be followed (G08108)
        verdict (used (num 0 <> num 0 <> num 65 <> num 1 <> [12, 23, 12, 12] <> [14]) sans) @?= (CffInTable, [29], []),
      testCase "root ADR 0420 I2: a seac in a glyph not used is not followed" $
        verdict' [2] (used (seac 256 193) sans) @?= clean,
      testCase "root ADR 0420 I3: no glyph of the fonts of the repository has a wrong seac" $ do
        cffSeac (checkCffReferences sans [0 .. sansGlyphs - 1]) @?= []
        cffSeac (checkCffReferences han [0 .. hanGlyphs - 1]) @?= []
        cffSeac (checkCffReferences noto [0 .. notoGlyphs - 1]) @?= []
    ]
  where
    verdict = verdict' [29]
    verdict' gids f = let r = checkCffReferences f gids in (cffCheck r, cffUnverifiable r, cffSeac r)
    clean = (CffInTable, [], [])
    out = (CffOutOfTable, [], [])
    wrong e = (CffInTable, [], [(29, e)])
    -- adx ady bchar achar endchar, the offsets 0
    seac :: Int -> Int -> [Word8]
    seac b a = num 0 <> num 0 <> num b <> num a <> [14]
    call :: Int -> [Word8]
    call k = num k <> [10]
    -- the glyph used b, the base A, the accent grave and the local subroutine 503
    used program f = expect 51650 [134, 248, 81] f (patch 51650 56 14 program f)
    base program f = expect 51363 [97, 29, 14] f (patch 51363 3 14 program f)
    accent program f = expect 116734 [123, 248, 49] f (patch 116734 15 14 program f)
    subroutine503 program f = expect 130482 [57, 251, 118] f (patch 130482 34 11 program f)
    brokenDivision = [140, 12, 23, 255, 0, 0, 0x80, 0, 12, 11, 12, 12, 12, 18, 11]
    -- the three-byte end offset of a CharString in the CharStrings INDEX
    charStringEnd :: Int -> Int -> ByteString -> ByteString
    charStringEnd at v f = BS.take at f <> BS.pack [fromIntegral (v `shiftR` 16), fromIntegral (v `shiftR` 8), fromIntegral v] <> BS.drop (at + 3) f
    expect at bytes f patched = if BS.unpack (BS.take (length bytes) (BS.drop at f)) == bytes then patched else error ("not the bytes at " <> show at)

{- | Subroutines read by their number (root ADR 0812). Subroutine k of the
small tables draws a contour whose top is its own height, so a number off
by one gives another top.
-}
subroutineTests :: ByteString -> TestTree
subroutineTests han =
  testGroup
    "subroutines by their number (root ADR 0812)"
    [ testCase "root ADR 0812 I2: subroutine numbers at the edges" $ do
        -- the count of the subroutines and the bias it gives
        forM_ [(1, 107), (1239, 107), (1240, 1131), (33899, 1131), (33900, 32768)] $ \(n, b) -> do
          let numbers = [-b, n - 1 - b, -b - 1, n - b]
              expected = [drawn 0, drawn (n - 1), Nothing, Nothing]
              tops t = map (cffGlyphTop t) [0 .. 3]
          assertEqual (show n <> " local subroutines") expected (tops (synthetic (map (calling callsubr . number) numbers) (contours n) []))
          assertEqual (show n <> " global subroutines") expected (tops (synthetic (map (calling callgsubr . number) numbers) [] (contours n)))
        -- a font without subroutines, called and not called
        let without = synthetic [calling callsubr (num (-107)), calling callgsubr (num (-107)), calling callsubr (num 0), contour 5 <> [14]] [] []
        map (cffGlyphTop without) [0 .. 3] @?= [Nothing, Nothing, Nothing, Just (Just 5)]
        -- 2^64 - 107, which wraps around to -107 in an Int: 1 doubled 64 times by dup add, then 107 sub
        let wrapping = num 1 <> concat (replicate 64 [12, 27, 12, 10]) <> num 107 <> [12, 11]
        cffGlyphTop (synthetic [calling callsubr wrapping] (contours 1) []) 0 @?= drawn 0
        cffGlyphTop (synthetic [calling callgsubr wrapping] [] (contours 1)) 0 @?= drawn 0,
      testCase "root ADR 0812 I1, I2: calls by the Font DICT of a glyph" $ do
        -- the Font DICTs 0 to 7 of the subset of Source Han Sans have 114, 0,
        -- 11937, 180, 250, 13, 0 and 156 local subroutines; the glyphs of
        -- those that have any call one
        font <- loadFont han >>= either (assertFailure . show) pure
        let upem = toRational (fontUnitsPerEm font)
        forM_ (zip [0 :: Int ..] [[112, 182, 471], [0], [742, 744, 752], [503, 505, 507], [2, 3, 8], [10189, 10190, 10191], [17, 18, 19], [10218, 10220, 10222]]) $ \(fd, gids) ->
          forM_ gids $ \g ->
            assertEqual ("Font DICT " <> show fd <> ", glyph " <> show g) (Just ((* upem) <$> outlineTop (glyphOutline font g))) (cffGlyphTop (cffOf han) g)
        -- the Font DICTs: one subroutine, no Private DICT, a Private DICT without
        -- Subrs, and 1240 subroutines. Glyph 6 names a Font DICT the table has
        -- not, and glyph 7 is past the ranges of FDSelect.
        let first = calling callsubr (num (-107))
            cid =
              cidSynthetic
                [first, first, contour 5 <> [14], first, calling callsubr (num (-1131)), calling callsubr (num 108), first, first]
                [Just (contours 1), Nothing, Just [], Just (contours 1240)]
                [(0, 0), (1, 1), (3, 2), (4, 3), (6, 4)]
                7
        map (cffGlyphTop cid) [0 .. 7] @?= [drawn 0, Nothing, Just (Just 5), Nothing, drawn 0, drawn 1239, Nothing, Nothing],
      localOption (mkTimeout 30_000_000) $
        testCase "root ADR 0812 I3: many calls into a large index" $ do
          -- glyph 0 calls the last local and the last global subroutine by
          -- turns, three operators and operands a call, and ends in a seac of A
          -- and B (glyphs 34 and 35 of ISOAdobe): 99998 of the 100000 it may run
          let lastCall op = num 32766 <> [op]
              calls = concat (replicate 16665 (lastCall callsubr <> lastCall callgsubr)) <> lastCall callsubr
              glyph = calls <> num 0 <> num 0 <> num 65 <> num 66 <> [14]
              returns = replicate 65535 [11]
              table = synthetic (glyph : replicate 35 [14]) returns returns
          seacComponents table (replicate 20 0) @?= concat (replicate 20 [34, 35])
    ]
  where
    callsubr = 10
    callgsubr = 29
    calling :: Word8 -> [Word8] -> [Word8]
    calling op operand = operand <> [op, 14]
    contours :: Int -> [[Word8]]
    contours n = [contour (height k) <> [11] | k <- [0 .. n - 1]]
    -- 0 y rmoveto 10 0 rlineto
    contour :: Int -> [Word8]
    contour y = num 0 <> num y <> [21] <> num 10 <> num 0 <> [5]
    -- the heights of 33900 subroutines are all numbers of 16 bits
    height k = k - 16950
    drawn = Just . Just . fromIntegral . height
    -- a number, by sub or add when it is not one of 16 bits
    number v
      | v < -32768 = num (-32768) <> num (-32768 - v) <> [12, 11]
      | v > 32767 = num 32767 <> num (v - 32767) <> [12, 10]
      | otherwise = num v

-- | The bytes of a font file from an offset replaced by a program, the rest of the length filled.
patch :: Int -> Int -> Word8 -> [Word8] -> ByteString -> ByteString
patch at len fill program f
  | length program > len = error ("a program longer than " <> show len)
  | otherwise = BS.take at f <> BS.pack program <> BS.replicate (len - length program) fill <> BS.drop (at + len) f

-- | A number of a Type 2 CharString.
num :: Int -> [Word8]
num v
  | v >= -107 && v <= 107 = [fromIntegral (v + 139)]
  | v >= 108 && v <= 1131 = let w = v - 108 in [fromIntegral (247 + w `div` 256), fromIntegral (w `mod` 256)]
  | v <= -108 && v >= -1131 = let w = negate v - 108 in [fromIntegral (251 + w `div` 256), fromIntegral (w `mod` 256)]
  | otherwise = [28, fromIntegral (v `shiftR` 8), fromIntegral v]

{- | A name-keyed CFF table with the CharStrings, the local subroutines (none:
no Subrs in the Private DICT) and the global subroutines. Every offset of
the Top DICT is a five-byte integer, so its size does not depend on them.
-}
synthetic :: [[Word8]] -> [[Word8]] -> [[Word8]] -> ByteString
synthetic glyphs locals globals =
  let header = BS.pack [1, 0, 4, 4]
      name = index ["X"]
      top c ps po = index [int5 c <> BS.pack [17] <> int5 ps <> int5 po <> BS.pack [18]]
      strings = index []
      gsubrs = index (map BS.pack globals)
      csOff = BS.length (header <> name <> top 0 0 0 <> strings <> gsubrs)
      cs = index (map BS.pack glyphs)
      private = if null locals then BS.empty else int5 6 <> BS.pack [19]
      privOff = csOff + BS.length cs
      lsubrs = if null locals then BS.empty else index (map BS.pack locals)
   in header <> name <> top csOff (BS.length private) privOff <> strings <> gsubrs <> cs <> private <> lsubrs

{- | A CID-keyed CFF table with the CharStrings, the local subroutines of
each Font DICT (Nothing: no Private DICT; none: no Subrs in it), and the
ranges and the sentinel of an FDSelect of format 3.
-}
cidSynthetic :: [[Word8]] -> [Maybe [[Word8]]] -> [(Int, Word8)] -> Int -> ByteString
cidSynthetic glyphs fontDicts ranges sentinel =
  let header = BS.pack [1, 0, 4, 4]
      name = index ["X"]
      -- the ROS, CharStrings, FDArray and FDSelect
      top c a s = index [int5 0 <> int5 0 <> int5 0 <> BS.pack [12, 30] <> int5 c <> BS.pack [17] <> int5 a <> BS.pack [12, 36] <> int5 s <> BS.pack [12, 37]]
      csOff = BS.length (header <> name <> top 0 0 0 <> index [] <> index [])
      cs = index (map BS.pack glyphs)
      selectOff = csOff + BS.length cs
      be16 v = BS.pack [fromIntegral (v `shiftR` 8), fromIntegral v]
      select = BS.pack [3] <> be16 (length ranges) <> BS.concat [be16 g <> BS.pack [fd] | (g, fd) <- ranges] <> be16 sentinel
      arrayOff = selectOff + BS.length select
      privates = map (fmap private) fontDicts
      private locals = if null locals then (0, BS.empty) else (6, int5 6 <> BS.pack [19] <> index (map BS.pack locals))
      array offs = index [maybe BS.empty (\(size, _) -> int5 size <> int5 off <> BS.pack [18]) p | (p, off) <- zip privates offs]
      bodies = map (maybe BS.empty snd) privates
      offsets = scanl (+) (arrayOff + BS.length (array (0 <$ privates))) (map BS.length bodies)
   in header <> name <> top csOff arrayOff selectOff <> index [] <> index [] <> cs <> select <> array offsets <> BS.concat bodies

-- | An INDEX with four-byte offsets.
index :: [ByteString] -> ByteString
index [] = BS.pack [0, 0]
index items =
  let offsets = scanl (+) 1 (map BS.length items)
   in BS.pack [fromIntegral (length items `shiftR` 8), fromIntegral (length items), 4] <> BS.concat (map be32 offsets) <> BS.concat items

int5 :: Int -> ByteString
int5 v = BS.cons 29 (be32 v)

be32 :: Int -> ByteString
be32 v = BS.pack [fromIntegral (v `shiftR` s) | s <- [24, 16, 8, 0]]

-- | A version 1.0 TTC holding the one sfnt font; its table offsets move by the 16 bytes of the header.
asCollection :: ByteString -> ByteString
asCollection font =
  let numTables = fromIntegral (BS.index font 4) * 256 + fromIntegral (BS.index font 5) :: Int
      u32 o = foldl (\a i -> a * 256 + fromIntegral (BS.index font (o + i))) 0 [0 .. 3] :: Int
      record k = let r = 12 + 16 * k in BS.take 8 (BS.drop r font) <> be32 (u32 (r + 8) + 16) <> BS.take 4 (BS.drop (r + 12) font)
   in "ttcf" <> be32 0x00010000 <> be32 1 <> be32 16 <> BS.take 12 font <> BS.concat (map record [0 .. numTables - 1]) <> BS.drop (12 + 16 * numTables) font

{- | A name-keyed CFF table made CID-keyed (golem-pdf ADR 0019). Source Sans
Pro is name-keyed, the subset of Source Han Sans CID-keyed. The outlines
are compared as sofel reads them, from the OpenType font before and from
the bare CFF table after. The seac rows rewrite the glyph b of Source Sans
Pro as the seac rows of root ADR 0420 do.
-}
cidKeyedTests :: (ByteString, Int) -> (ByteString, Int) -> TestTree
cidKeyedTests (sans, sansGlyphs) (han, _) =
  testGroup
    "a name-keyed CFF made CID-keyed (golem-pdf ADR 0019)"
    [ testCase "golem-pdf ADR 0019 I1: the Top DICT has the ROS and CIDCount, and neither Encoding nor Private" $ do
        converted <- convert sans
        let ops = map fst (topDict converted)
        take 1 ops @?= [1230]
        assertBool (show ops) (1234 `elem` ops && 1236 `elem` ops && 1237 `elem` ops && 15 `elem` ops)
        assertBool (show ops) (16 `notElem` ops && 18 `notElem` ops)
        -- Adobe-Identity-0, CIDCount the number of glyphs
        let strings = stringIndex converted
            sid v = if v < 391 then Nothing else Just (strings !! (v - 391))
        case lookup 1230 (topDict converted) of
          Just [r, o, s] -> (sid r, sid o, s) @?= (Just "Adobe", Just "Identity", 0)
          other -> assertFailure (show other)
        lookup 1234 (topDict converted) @?= Just [sansGlyphs],
      testCase "golem-pdf ADR 0019 I1: a CID-keyed table stays as it is" $ do
        let cff = cffOf han
        cidKeyedCff (IntSet.fromList [0, 503]) cff @?= Right cff,
      testCase "golem-pdf ADR 0019 I2: every CID has the outline of the glyph of its number" $ do
        converted <- convert sans
        before <- loadFont sans >>= either (assertFailure . show) pure
        converted' <- loadFont converted >>= either (assertFailure . show) pure
        forM_ [0 .. sansGlyphs - 1] $ \g ->
          assertEqual ("glyph " <> show g) (glyphOutline before g) (glyphOutline converted' g),
      testCase "golem-pdf ADR 0019 I2: a seac becomes the outline of its base and its moved accent, without hints" $ do
        -- b as A with grave 120 units right and 30 up, with a width; and with no offset
        forM_ [num 200 <> num 120 <> num 30 <> num 65 <> num 193 <> [14], num 0 <> num 0 <> num 65 <> num 193 <> [14]] $ \program -> do
          let font = used program sans
          converted <- convert font
          before <- loadFont font >>= either (assertFailure . show) pure
          converted' <- loadFont converted >>= either (assertFailure . show) pure
          assertEqual "the outline of b" (glyphOutline before 29) (glyphOutline converted' 29)
          -- base and accent stay where they were
          forM_ [2, 1804] $ \g -> assertEqual ("glyph " <> show g) (glyphOutline before g) (glyphOutline converted' g)
          -- the CharString of b has no hint and no seac: only rmoveto, rlineto, rrcurveto and endchar
          let cs = charStrings converted !! 29
          assertBool (show (BS.unpack cs)) (all (`elem` [5, 8, 14, 21]) (operators cs))
          assertBool "ends in endchar" (BS.last cs == 14)
          -- the outline is drawn: the seac of b drew nothing by itself
          assertBool (show (BS.unpack cs)) (21 `elem` operators cs),
      testCase "golem-pdf ADR 0019 I2: the base and the accent of a seac are kept in the subset; none when the font has not them" $ do
        -- b as A (glyph 2) with grave (glyph 1804)
        seacComponents (cffOf (used (num 0 <> num 0 <> num 65 <> num 193 <> [14]) sans)) [29] @?= [2, 1804]
        seacComponents (cffOf (used (num 0 <> num 0 <> num 0 <> num 193 <> [14]) sans)) [29] @?= [1804]
        seacComponents (cffOf sans) [29] @?= [],
      testCase "golem-pdf ADR 0020 I6: a seac of a glyph used whose base or accent the font has not is CidKeyedMissingComponent" $ do
        -- bchar 0, then achar 0: the code 0 has no character in StandardEncoding
        cidKeyedCff (IntSet.fromList [0, 29]) (cffOf (used (num 0 <> num 0 <> num 0 <> num 193 <> [14]) sans)) @?= Left [CidKeyedMissingComponent 29]
        cidKeyedCff (IntSet.fromList [0, 29]) (cffOf (used (num 0 <> num 0 <> num 65 <> num 0 <> [14]) sans)) @?= Left [CidKeyedMissingComponent 29],
      testCase "golem-pdf ADR 0020 I6: two glyphs used whose seacs miss a component are each CidKeyedMissingComponent, in the order of their numbers" $ do
        -- b (29) without its base, grave (1804) without its accent
        let font = accent (num 0 <> num 0 <> num 65 <> num 0 <> [14]) (used (num 0 <> num 0 <> num 0 <> num 193 <> [14]) sans)
        cidKeyedCff (IntSet.fromList [1804, 0, 29]) (cffOf font) @?= Left [CidKeyedMissingComponent 29, CidKeyedMissingComponent 1804]
        -- grave not used: b alone
        cidKeyedCff (IntSet.fromList [0, 29]) (cffOf font) @?= Left [CidKeyedMissingComponent 29],
      testCase "golem-pdf ADR 0020 I4: a seac of a glyph not used whose base the font has not is a CharString of length 0" $ do
        let font = used (num 0 <> num 0 <> num 0 <> num 193 <> [14]) sans
        converted <- either (assertFailure . show) pure (cidKeyedCff (IntSet.fromList [0, 2]) (cffOf font))
        BS.length (charStrings converted !! 29) @?= 0
        -- the others are written as the other glyphs are
        length (charStrings converted) @?= sansGlyphs
        assertBool "glyph 2" (not (BS.null (charStrings converted !! 2))),
      testCase "golem-pdf ADR 0020 I4: a seac of a glyph not used whose accent is a seac again is a CharString of length 0" $ do
        -- b as A with grave, grave as A with B: grave converts, b cannot be read
        let font = accent (num 0 <> num 0 <> num 65 <> num 66 <> [14]) (used (num 0 <> num 0 <> num 65 <> num 193 <> [14]) sans)
        converted <- either (assertFailure . show) pure (cidKeyedCff (IntSet.fromList [0, 2]) (cffOf font))
        BS.length (charStrings converted !! 29) @?= 0
        assertBool "grave" (not (BS.null (charStrings converted !! 1804)))
        -- used, it cannot be read
        cidKeyedCff (IntSet.fromList [0, 29]) (cffOf font) @?= Left [CidKeyedUnreadable 29],
      testCase "golem-pdf ADR 0019 I6: the top of the control box of a CFF glyph" $ do
        font <- loadFont sans >>= either (assertFailure . show) pure
        let upem = toRational (fontUnitsPerEm font)
        forM_ [0, 2, 29, 1804] $ \g -> do
          cffGlyphTop (cffOf sans) g @?= Just ((* upem) <$> outlineTop (glyphOutline font g))
    ]
  where
    convert f = either (assertFailure . show) pure (cidKeyedCff (IntSet.fromList [0 .. sansGlyphs - 1]) (cffOf f))
    used = patch 51650 56 14
    -- the CharString of grave (glyph 1804, 15 bytes)
    accent = patch 116734 15 14

-- | The largest y of the points of an outline, in em; Nothing when it has none.
outlineTop :: GlyphOutline -> Maybe Rational
outlineTop outline = if null ys then Nothing else Just (maximum ys)
  where
    ys = case outline of
      OutlinePath segs -> concatMap segmentYs segs
      other -> error (show other)
    segmentYs = \case
      OutlineMove (_, y) -> [y]
      OutlineLine (_, y) -> [y]
      OutlineQuad (_, a) (_, b) -> [a, b]
      OutlineCubic (_, a) (_, b) (_, c) -> [a, b, c]
      OutlineClose -> []

-- | The CFF table of an OpenType font.
cffOf :: ByteString -> ByteString
cffOf f = fromMaybe (error "no CFF table") (sfntCffTable f)

-- the reading of a CFF table by the tests, on its own

be :: ByteString -> Int -> Int -> Int
be b n o = foldl (\a i -> a * 256 + fromIntegral (BS.index b (o + i))) 0 [0 .. n - 1]

-- | The items of an INDEX and the offset after it.
indexItems :: ByteString -> Int -> ([ByteString], Int)
indexItems b o =
  let count = be b 2 o
      size = be b 1 (o + 2)
      offs = [be b size (o + 3 + i * size) | i <- [0 .. count]]
      base = o + 3 + (count + 1) * size - 1
   in if count == 0 then ([], o + 2) else ([BS.take (y - x) (BS.drop (base + x) b) | (x, y) <- zip offs (drop 1 offs)], base + last offs)

{- | The integer operands of the entries of a DICT (reals as 0). The
operand of four bytes is signed through Int32, as the Int of wasm32 has
32 bits and holds neither 0x80000000 nor 0x100000000.
-}
dictEntries :: ByteString -> [(Int, [Int])]
dictEntries = go []
  where
    go ops b = case BS.unpack (BS.take 1 b) of
      [] -> []
      [b0]
        | b0 == 12 -> (1200 + fromIntegral (BS.index b 1), reverse ops) : go [] (BS.drop 2 b)
        | b0 <= 21 -> (fromIntegral b0, reverse ops) : go [] (BS.drop 1 b)
        | b0 == 28 -> let v = be b 2 1 in go ((if v >= 0x8000 then v - 0x10000 else v) : ops) (BS.drop 3 b)
        | b0 == 29 -> go (fromIntegral (fromIntegral (be b 4 1) :: Int32) : ops) (BS.drop 5 b)
        | b0 == 30 -> let n = maybe (BS.length b) (+ 2) (BS.findIndex (\w -> w `mod` 16 == 15 || w `div` 16 == 15) (BS.drop 1 b)) in go (0 : ops) (BS.drop n b)
        | b0 >= 32 && b0 <= 246 -> go ((fromIntegral b0 - 139) : ops) (BS.drop 1 b)
        | b0 >= 247 && b0 <= 250 -> go (((fromIntegral b0 - 247) * 256 + fromIntegral (BS.index b 1) + 108) : ops) (BS.drop 2 b)
        | otherwise -> go (negate ((fromIntegral b0 - 251) * 256 + fromIntegral (BS.index b 1) + 108) : ops) (BS.drop 2 b)
      _ -> []

topDict :: ByteString -> [(Int, [Int])]
topDict b =
  let (_, afterNames) = indexItems b (be b 1 2)
      (tops, _) = indexItems b afterNames
   in concatMap dictEntries (take 1 tops)

stringIndex :: ByteString -> [ByteString]
stringIndex b =
  let (_, afterNames) = indexItems b (be b 1 2)
      (_, afterTops) = indexItems b afterNames
   in fst (indexItems b afterTops)

charStrings :: ByteString -> [ByteString]
charStrings b = case lookup 17 (topDict b) of
  Just [o] -> fst (indexItems b o)
  other -> error (show other)

-- | The operators of a CharString without subroutine calls, numbers skipped.
operators :: ByteString -> [Int]
operators b = case BS.unpack (BS.take 1 b) of
  [] -> []
  [b0]
    | b0 == 28 -> operators (BS.drop 3 b)
    | b0 == 255 -> operators (BS.drop 5 b)
    | b0 >= 32 && b0 <= 246 -> operators (BS.drop 1 b)
    | b0 >= 247 -> operators (BS.drop 2 b)
    | b0 == 12 -> (1200 + fromIntegral (BS.index b 1)) : operators (BS.drop 2 b)
    | otherwise -> fromIntegral b0 : operators (BS.drop 1 b)
  _ -> []
