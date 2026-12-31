{- | The material of a plate and the role deboss (root ADR 0839), as a build
writes them into plates.json. The numbers of the tests are those of the
invariants of the ADR.
-}
module PlateMaterialSpec (plateMaterialTests) where

import Control.Monad (forM_)
import Data.Aeson (Value (..), eitherDecodeStrict')
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.Foldable (toList)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Syntax
import SeparatePlatesSpec (Parted (..), Setting (..), buildAt, codes, hex, manifestOf, parted, pdfsOf)
import Support
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | A plate of a name and a role, with lines more.
plate :: T.Text -> T.Text -> T.Text -> T.Text
plate name role more = "\n[[plate]]\nname = \"" <> name <> "\"\nrole = \"" <> role <> "\"\ncmyk = [0, 19660, 52428, 0]\n" <> (if role == "height" then "maxUm = 100\n" else "") <> more

-- | A swatch of the whole of a plate, overprinting.
swatch :: T.Text -> T.Text -> T.Text
swatch name inked = "\n[color.swatches." <> name <> "]\nplates = { \"" <> inked <> "\" = 65535 }\noverprint-fill = true\noverprint-stroke = true\n"

-- | The key material with a string, every character of which is escaped as TOML can.
material :: T.Text -> T.Text
material value = "material = \"" <> T.concatMap escaped value <> "\"\n"
  where
    escaped c
      | c < ' ' || c `elem` ("\"\\\DEL\x85" :: String) = "\\u" <> T.justifyRight 4 '0' (hexOf (fromEnum c))
      | otherwise = T.singleton c
    hexOf n = if n < 16 then digit n else hexOf (n `div` 16) <> digit (n `mod` 16)
    digit n = T.take 1 (T.drop n "0123456789abcdef")

built :: Setting -> [T.Text] -> T.Text -> IO Parted
built setting style = parted (manifestOf setting) (horizontalStyle <> TE.encodeUtf8 (T.concat style))

-- | The build of a project that has no build yet, for the errors of its style.
stopped :: [T.Text] -> IO Parted
stopped style = withSystemTempDirectory "golem-material" $ \tmp -> do
  writeProject tmp miniManifest (horizontalStyle <> TE.encodeUtf8 (T.concat style)) "本文\n" []
  buildAt tmp

platesJson :: Parted -> IO BS.ByteString
platesJson b = do
  codes b @?= []
  maybe (assertFailure "no plates.json") pure (Map.lookup "plates.json" (bFiles b))

field :: KeyMap.Key -> Value -> Maybe Value
field key = \case
  Object o -> KeyMap.lookup key o
  _ -> Nothing

-- | The materials of the plates of a record.
materials :: BS.ByteString -> [Maybe Value]
materials json = case eitherDecodeStrict' json of
  Right v | Just (Array plates) <- field "plates" v -> map (field "material") (toList plates)
  _ -> []

plateMaterialTests :: TestTree
plateMaterialTests =
  testGroup
    "the material of a plate and deboss (root ADR 0839)"
    [ testCase "root ADR 0839 I1, I2: plates.json version" $
        forM_ ["spot", "white", "varnish", "op-varnish", "high-uv", "emboss", "pseudo-emboss", "foil", "height", "deboss"] $ \role ->
          forM_ [Nothing, Just "No.8"] $ \kind -> do
            b <- built InPdf [plate "A plate" role (maybe "" material kind)] "本文\n"
            json <- platesJson b
            (pdf, _) <- pdfsOf b
            let height = if role == "height" then "100" else "null"
                (version, more) = case kind of
                  Just name -> ("2", ",\"material\":\"" <> name <> "\"")
                  Nothing | role == "deboss" -> ("2", ",\"material\":null")
                  Nothing -> ("1", "")
            TE.decodeUtf8 json @?= "{\"version\":" <> version <> ",\"pdfSha256\":\"" <> hex pdf <> "\",\"plates\":[{\"name\":\"A plate\",\"role\":\"" <> role <> "\",\"cmyk\":[0,19660,52428,0],\"maxUm\":" <> height <> more <> "}]}",
      testCase "root ADR 0839 I1: a book without a plate has no plates.json" $ do
        b <- built InPdf [] "本文\n"
        codes b @?= []
        Map.member "plates.json" (bFiles b) @?= False,
      testCase "root ADR 0839 I2, I3: one foil of two with a material" $ do
        json <- platesJson =<< built InPdf [plate "Foil B" "foil" "", plate "Foil A" "foil" (material "ツヤ消し金 No.8")] "本文\n"
        assertBool "version 2" ("{\"version\":2," `BS.isPrefixOf` json)
        materials json @?= [Just (String "ツヤ消し金 No.8"), Just Null],
      testCase "root ADR 0839 I3: material is kept as written" $
        forM_ ["\"金\" の箔", "a\\b\\u0041", "か\x3099と\x304c", "  前後の空白 ", " ", "\x3000", "<&>/\x1f4d6\x2028"] $ \written -> do
          json <- platesJson =<< built InPdf [plate "Foil" "foil" (material written)] "本文\n"
          materials json @?= [Just (String written)],
      testCase "root ADR 0839 I3: an empty material and one with a control character are errors of the style" $
        forM_ ["", "金\n銀", "\n", "\t", "\0", "\DEL", "\x85"] $ \written -> do
          b <- stopped [plate "Foil" "foil" (material written)]
          name <- stopped [plate "" "foil" ""]
          assertBool "an error" (not (null (codes b)))
          codes b @?= codes name
          [diagMessage d | d <- bDiagnostics b, isError d, "material" `T.isInfixOf` diagMessage d] /= [] @? show (bDiagnostics b)
          Map.keys (bFiles b) @?= [],
      testCase "root ADR 0839 I4: material does not change the pages" $ do
        let book setting more = built setting [plate "Foil" "foil" more, plate "Sunk" "deboss" "", swatch "gold" "Foil", swatch "sunk" "Sunk"] "本文の[color gold: 箔]と[color sunk: 型]\n"
        forM_ [InPdf, Separate] $ \setting -> do
          plain <- book setting ""
          codes plain @?= []
          forM_ ["No.8", "ツヤ消し金"] $ \name -> do
            b <- book setting (material name)
            Map.keys (bFiles b) @?= Map.keys (bFiles plain)
            same <- (==) <$> pdfsOf b <*> pdfsOf plain
            assertBool "the PDFs are the same" same
            map diagMessage (bDiagnostics b) @?= map diagMessage (bDiagnostics plain),
      testCase "root ADR 0839 I2, I3: the plates in PDFs of their own keep their materials in finishing-plates.json" $ do
        let source = "[color gold: 箔]と[color sunk: 型]\n"
        b <- built Separate [plate "Foil" "foil" (material "金 \"No.8\""), plate "Sunk" "deboss" "", plate "P red" "spot" "", swatch "gold" "Foil", swatch "sunk" "Sunk"] source
        codes b @?= []
        (_, apart) <- pdfsOf b
        Map.keys apart @?= [".01-foil.pdf", ".02-deboss.pdf"]
        record <- maybe (assertFailure "no record") pure (Map.lookup "finishing-plates.json" (bFiles b))
        materials record @?= [Just (String "金 \"No.8\""), Just Null]
        -- the version is of the plates left in the PDF for print (root ADR 0840)
        json <- platesJson b
        assertBool "version 1" ("{\"version\":1," `BS.isPrefixOf` json)
        materials json @?= [Nothing]
        left <- platesJson =<< built Separate [plate "Foil" "foil" "", plate "P red" "spot" (material "DIC 1"), swatch "gold" "Foil"] "[color gold: 箔]\n"
        assertBool "version 2" ("{\"version\":2," `BS.isPrefixOf` left)
        materials left @?= [Just (String "DIC 1")],
      testCase "root ADR 0839 I2: a swatch of a deboss needs its overprints as one of an emboss does" $ do
        let stops role = do
              b <- stopped [plate "Type" role "", "\n[color.swatches.type]\nplates = { Type = 65535 }\n"]
              pure [(diagCode d, diagMessage d) | d <- bDiagnostics b, isError d]
        sunk <- stops "deboss"
        assertBool (show sunk) (any (("overprint-stroke" `T.isInfixOf`) . snd) sunk)
        stops "emboss" >>= (@?= sunk)
    ]
