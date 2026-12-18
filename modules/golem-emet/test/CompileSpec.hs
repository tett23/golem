module CompileSpec (compileTests) where

import Control.Monad (forM_)
import Data.Bits (shiftL, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word32, Word8)
import Golem.Emet.Wasm (compileEmetToWasm)
import Test.Tasty
import Test.Tasty.HUnit

compileTests :: TestTree
compileTests =
  testGroup
    "root ADR 0557: emet to wasm plugin"
    [ testCase "root_adr0557_i2_deterministic_zero_import_wasm" $ do
        let src =
              T.unlines
                [ "helper :: String -> String",
                  "helper s = \"前置き: \" ++ s",
                  "",
                  "pub prefix :: String -> Inlines",
                  "prefix message = inline::text (helper message)"
                ]
            files = Map.singleton "prefix.emet" src
        r1 <- compileEmetToWasm "prefix.emet" files
        r2 <- compileEmetToWasm "prefix.emet" files
        case (r1, r2) of
          (Right (name1, wasm1), Right (name2, wasm2)) -> do
            name1 @?= "prefix"
            name2 @?= "prefix"
            wasm1 @?= wasm2
            let (imports, exports) = inspectWasmImportsAndExports wasm1
            imports @?= 0
            forM_
              [ "memory",
                "golem_abi_version",
                "golem_alloc",
                "golem_dealloc",
                "golem_describe",
                "golem_invoke"
              ]
              $ \req -> assertBool ("missing export " <> T.unpack req) (Set.member req exports)
          other -> assertFailure ("expected both compilations to succeed, got: " <> show other),
      testCase "root_adr0557_i3_rejects_unsupported_and_preserves_contract" $ do
        assertRejects
          "no exports"
          (T.unlines ["helper :: String -> String", "helper s = s"])
        assertRejects
          "two exports"
          ( T.unlines
              [ "pub a :: String -> Inlines",
                "a s = inline::text s",
                "pub b :: String -> Inlines",
                "b s = inline::text s"
              ]
          )
        assertRejects
          "block export"
          ( T.unlines
              [ "@block",
                "pub blk :: String -> Blocks",
                "blk s = block::para (inline::text s)"
              ]
          )
        assertRejects
          "non-String parameter"
          ( T.unlines
              [ "pub bad :: Int -> Inlines",
                "bad n = inline::text (String.fromInt n)"
              ]
          )
        assertRejects
          "file effect"
          ( T.unlines
              [ "pub bad :: String -> <GolemFile> Inlines",
                "bad s = inline::text (perform GolemFile.read s)"
              ]
          )
        assertRejects
          "recursion"
          ( T.unlines
              [ "loop :: Int -> String",
                "loop n = if n <= 0 then \"\" else loop (n - 1)",
                "pub bad :: String -> Inlines",
                "bad _ = inline::text (loop 3)"
              ]
          )
        assertRejects
          "lazy"
          ( T.unlines
              [ "useLazy :: lazy String -> String",
                "useLazy s = s",
                "pub bad :: String -> Inlines",
                "bad s = inline::text (useLazy (lazy s))"
              ]
          )
    ]
  where
    assertRejects :: String -> Text -> Assertion
    assertRejects label src = do
      res <- compileEmetToWasm "bad.emet" (Map.singleton "bad.emet" src)
      case res of
        Left diags -> assertBool (label <> ": expected non-empty diagnostics") (not (null diags))
        Right (name, _) -> assertFailure (label <> ": expected failure, got export " <> T.unpack name)

inspectWasmImportsAndExports :: ByteString -> (Int, Set.Set Text)
inspectWasmImportsAndExports bs
  | BS.take 8 bs /= BS.pack [0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00] =
      error "invalid wasm magic/version"
  | otherwise = go 8 0 Set.empty
  where
    go pos impCount exps
      | pos >= BS.length bs = (impCount, exps)
      | otherwise =
          let secId = BS.index bs pos
              (secLen, p1) = readUleb (pos + 1)
              secEnd = p1 + fromIntegral secLen
           in case secId of
                2 ->
                  let (cnt, _) = readUleb p1
                   in go secEnd (impCount + fromIntegral cnt) exps
                7 ->
                  let (cnt, p2) = readUleb p1
                      exps' = parseExports (fromIntegral cnt) p2 exps
                   in go secEnd impCount exps'
                _ -> go secEnd impCount exps

    parseExports :: Int -> Int -> Set.Set Text -> Set.Set Text
    parseExports 0 _ acc = acc
    parseExports n p acc =
      let (nameLen, p1) = readUleb p
          nameBytes = BS.take (fromIntegral nameLen) (BS.drop p1 bs)
          name = TE.decodeUtf8 nameBytes
          p2 = p1 + fromIntegral nameLen + 1
          (_, p3) = readUleb p2
       in parseExports (n - 1) p3 (Set.insert name acc)

    readUleb :: Int -> (Word32, Int)
    readUleb = loop 0 0
      where
        loop :: Word32 -> Int -> Int -> (Word32, Int)
        loop acc shift p =
          let b :: Word8
              b = BS.index bs p
              acc' = acc .|. (fromIntegral (b .&. 0x7f) `shiftL` shift)
           in if b < 0x80
                then (acc', p + 1)
                else loop acc' (shift + 7) (p + 1)
