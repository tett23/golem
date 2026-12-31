{- | The host of the module of golem import latex (root ADR 0883), on modules
made here. The rest of its behaviour is in LatexImportWasmSpec of golem-cli.
-}
module ImportSpec (importTests) where

import Control.Monad (forM_)
import Data.ByteString (ByteString)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Plugin.Import
import Golem.TestSupport.Wat (watToWasm)
import MachineCode (compileImport)
import Test.Tasty
import Test.Tasty.HUnit

importTests :: TestTree
importTests =
  testGroup
    "the module of golem import latex (root ADR 0883)"
    [ testCase "root ADR 0883 I2: a module with an import that golem does not answer has no machine code"
        $ forM_
          [ ("(import \"env\" \"system\" (func (param i32) (result i32)))", "env.system"),
            ("(import \"wasi_snapshot_preview1\" \"random_get\" (func (param i32 i32) (result i32)))", "random_get"),
            ("(import \"wasi_snapshot_preview1\" \"fd_write\" (func (param i32) (result i32)))", "fd_write"),
            ("(import \"wasi_snapshot_preview1\" \"fd_read\" (memory 1))", "fd_read")
          ]
        $ \(text, named) ->
          (compileImport =<< assembled ("(module " <> text <> ")")) >>= \case
            Left why -> assertBool (T.unpack why) (named `T.isInfixOf` why)
            Right _ -> assertFailure (T.unpack named),
      testCase "root ADR 0883 I7: a loop that allocates nothing uses all of its fuel" $ do
        code <- machineCode (made "(loop $forever (br $forever)) (i32.const 0)")
        run code importLimits {limitFuel = 1_000_000} >>= (@?= (Left OutOfFuel, 1_000_000)),
      testCase "root ADR 0883 I2: a module is a new one in each run" $ do
        code <- machineCode (made "(i32.store (i32.const 0) (i32.add (i32.load (i32.const 0)) (i32.const 1))) (if (i32.ne (i32.load (i32.const 0)) (i32.const 1)) (then (unreachable))) (i32.const 0)")
        first <- run code importLimits
        fst first @?= Right "ok"
        run code importLimits >>= (@?= first),
      testCase "root ADR 0883: a module without the functions of an import, or that is not machine code, is broken" $ do
        code <- machineCode "(module (memory (export \"memory\") 1))"
        run code importLimits >>= broken
        run "not machine code" importLimits >>= broken
    ]
  where
    run code limits = runImport code limits "" (const (pure (Left "no files")))
    broken = \case
      (Left (Broken _), _) -> pure ()
      other -> assertFailure (show other)

-- | A module that answers ok after the body given, if this returns 0.
made :: Text -> Text
made start =
  "(module (memory (export \"memory\") 1) (data (i32.const 1024) \"\\02\\00\\00\\00ok\")\
  \(func (export \"_initialize\")) (func (export \"import_init\") (param i32))\
  \(func (export \"import_alloc\") (param i32) (result i32) (i32.const 2048))\
  \(func (export \"import_start\") (param i32 i32) (result i32) "
    <> start
    <> ")\
       \(func (export \"import_give\") (param i32 i32 i32) (result i32) (i32.const 0))\
       \(func (export \"import_result\") (result i32) (i32.const 1024)))"

machineCode :: Text -> IO ByteString
machineCode text = assembled text >>= compileImport >>= either (assertFailure . T.unpack) pure

assembled :: Text -> IO ByteString
assembled text = watToWasm text >>= either (assertFailure . T.unpack) pure
