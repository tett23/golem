{-# LANGUAGE CPP #-}

module Main (main) where

import BookFiltersSpec (bookFiltersTests)
import CallsSpec (callsTests)
import CliSpec
import CodeGrammarsSpec (codeGrammarTests)
import DiagnosticSitesSpec
import DiagnosticsSpec
import ExceptionsSpec (exceptionsTests)
import FunctionLibrarySpec (functionLibraryTests)
import FunctionsSpec (functionsTests)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Golem.TestSupport.Skipped (defaultMainReportingSkips)
import Golem.TestSupport.Watchdog (watchTests)
import HalftoneDriverSpec (halftoneDriverTests)
import ImportGraphSpec (importGraphTests)
import SugarCallSpec (sugarCallTests)
import SugarFiltersSpec (sugarFiltersTests)
#ifdef GOLEM_PLUGINS
import NewPlanSpec (newPlanTests)
#endif
import NamesSpec (namesTests)
import NumberUnitBuildSpec (numberUnitBuildTests)
import PathDrawingSpec (pathDrawingTests)
import PublicationSpec (publicationTests)
import SamePlaceBooksSpec (samePlaceBooksTests)
import SecuritySpec
import SettingSpec (settingTests)
import SourcePositionSpec (sourcePositionTests)
import Test.Tasty
import UnwritableNumbersSpec (unwritableNumbersTests)
import VarsSpec (varsTests)

-- under the watchdog of golem-test-support: a test that runs for more than
-- 300 seconds of wall-clock time aborts the suite with its name (root ADR
-- 0500)
main :: IO ()
main = enterPackageDirectory >> defaultMainReportingSkips (const (watchTests 300 tests))

{- | The tests of diagnostics, functions, plugins, projects and the
commands near the CLI. golem-driver-test was split into four suites, each
with this first group, so that the names of the tests did not change (root
ADR 0416). The suite is -threaded and tasty runs them at the same time:
none of them changes the state of the process (environment variables, the
locale encoding, the current directory). Those that do are in
golem-driver-global-test (GlobalMain.hs, docs/adr/0146).
-}
tests :: TestTree
tests =
  testGroup
    "golem-driver (ADR 0001)"
    ( [ explainTests,
        noticeTests,
        halftoneDriverTests,
        testGroup "project diagnostics (golem-project ADR 0006)" projectDiagnosticTests,
        testGroup "reading stage (golem-parser ADR 0009)" readingTests,
        evalDiagnosticTests,
        functionsTests,
        callsTests,
        bookFiltersTests,
        samePlaceBooksTests,
        sourcePositionTests,
        sugarFiltersTests,
        sugarCallTests,
        pathDrawingTests,
        publicationTests,
        varsTests,
        importGraphTests,
        namesTests,
        unwritableNumbersTests,
        numberUnitBuildTests,
        functionLibraryTests,
        testGroup "output and layout diagnostic codes (golem-driver ADR 0016)" outputDiagnosticTests,
        securityTests,
        settingTests,
        codeGrammarTests,
        exceptionsTests
      ]
        <> newTests
        <> [ testGroup "golem preflight (golem-cli ADR 0006)" preflightTests,
             diagnosticSiteTests
           ]
    )

-- | The tests of golem new, only with the plugins, as the library (docs/adr ADR 0300).
newTests :: [TestTree]
#ifdef GOLEM_PLUGINS
newTests = [newProjectTests, newPlanTests]
#else
newTests = []
#endif
