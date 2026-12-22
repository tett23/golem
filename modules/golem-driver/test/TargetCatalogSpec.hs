-- | The targets of a build without --target, as the catalog says (root ADR 0774).
module TargetCatalogSpec (targetCatalogTests) where

import Control.Monad (forM_)
import Data.List (sort)
import Data.Text qualified as T
import Golem.Driver
import Golem.Syntax
import Support
import System.Directory (listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

targetCatalogTests :: TestTree
targetCatalogTests =
  testGroup
    "the catalog of the targets (root ADR 0774)"
    [ testCase "root ADR 0774 I2: a build without --target makes the targets of the catalog" $
        forM_ [(False, ""), (True, "\n[targets.markdown]\n")] $ \(declared, extra) ->
          withSystemTempDirectory "golem-catalog" $ \tmp -> do
            writeProject tmp (miniManifest <> extra) horizontalStyle "# 章\n\n本文。\n" []
            r <- build (defaultOptions tmp) {optTargets = Just allTargets, optFonts = fakeProvider}
            map diagCode (filter isError (brDiagnostics r)) @?= []
            made <- sort <$> listDirectory (tmp </> "build")
            made @?= sort [T.unpack (targetName t) | (t, d) <- targetCatalog, d == DefaultAlways || (d == DefaultDeclared && declared)]
    ]
