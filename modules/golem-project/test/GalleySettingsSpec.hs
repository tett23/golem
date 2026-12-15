{- | The format of the galley (root ADR 0662): the bundled galley/style.toml
under [galley] of style.toml, key by key, and the formats rejected at
their places.
-}
module GalleySettingsSpec (tests) where

import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Length (Unit (..), toSp)
import Golem.Project.Galley
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

fid :: FileId
fid = FileId 1

standard :: Galley
standard = Galley "A4" False 1 11 18 (20, 20, 20, 20) 40 5

codesAt :: Either [Diagnostic] a -> [(Text, Int)]
codesAt = either (map (\d -> (unCode (diagCode d), spanStart (diagSpan d)))) (const [])
  where
    unCode (DiagnosticCode c) = c

tests :: TestTree
tests =
  testGroup
    "the format of the galley (root ADR 0662)"
    [ testCase "root_adr0662_a1_isolation: galley/style.toml is bundled byte for byte, and it is the standard galley" $ do
        file <- BS.readFile "data/galley/style.toml"
        TE.encodeUtf8 bundledGalleyText @?= file
        resolveGalley fid "" @?= Right standard
        resolveGalley fid bundledGalleyText @?= Right standard,
      testCase "root_adr0662_a1_isolation: the standard galley is A4 with 11pt on 18pt, a column of 40mm 5mm from the text" $ do
        let a = galleyArea standard
            mm = toSp Mm
        gaCharacters a @?= 32
        gaLines a @?= 40
        gaRedlineColumn a @?= (mm 210 - mm 20 - mm 40, mm 40),
      testCase "root_adr0662_a1_isolation: [galley] with font-size-pt alone keeps the other keys" $
        resolveGalley fid "[galley]\nfont-size-pt = 12\n" @?= Right standard {gaFontSizePt = 12},
      testCase "root_adr0662_a1_isolation: every key over the bundled one" $
        resolveGalley fid "[galley]\npaper = \"B5\"\nwriting-mode = \"vertical\"\ncolumns = 2\nfont-size-pt = 9.5\nline-height-pt = 16\nmargin-mm = [15, 10, 15, 10.5]\nredline-width-mm = 35\nredline-gap-mm = 4\n"
          @?= Right (Galley "B5" True 2 9.5 16 (15, 10, 15, 10.5) 35 4),
      testCase "root_adr0662_a1_isolation: a column count or a size that is not positive is G03424 at its value" $ do
        let src = "[galley]\ncolumns = 0\n"
        codesAt (resolveGalley fid src) @?= [("G03424", T.length "[galley]\ncolumns = ")]
        codesAt (parseStyle fid "[galley]\nfont-size-pt = -1\n") @?= [("G03424", T.length "[galley]\nfont-size-pt = ")]
        codesAt (parseStyle fid "[galley]\nmargin-mm = [1, 2, 3]\n") @?= [("G03424", T.length "[galley]\nmargin-mm = ")]
        codesAt (parseStyle fid "[galley]\npaper = \"A3\"\n") @?= [("G03424", T.length "[galley]\npaper = ")],
      testCase "root_adr0662_a1_isolation: an unknown key of [galley] is G03006 at the key" $
        map fst (codesAt (parseStyle fid "[galley]\nfont-size = 12\n")) @?= ["G03006"],
      testCase "root_adr0662_a1_isolation: a format that leaves no text area is G03424 at [galley]" $ do
        -- at the name of the table
        codesAt (resolveGalley fid "[galley]\nmargin-mm = [20, 100, 20, 100]\n") @?= [("G03424", 1)]
        codesAt (resolveGalley fid "\n[galley]\nfont-size-pt = 20\nline-height-pt = 12\n") @?= [("G03424", 2)]
    ]
