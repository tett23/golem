module Main (main) where

import BibliographyFormatsSpec qualified
import BibliographyNamesSpec qualified
import BibliographySpec qualified
import CslRecordSpec qualified
import CslSpec qualified
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Test.Tasty

main :: IO ()
main = enterPackageDirectory >> defaultMain (testGroup "golem-bibliography" [BibliographySpec.tests, BibliographyFormatsSpec.tests, BibliographyNamesSpec.tests, CslSpec.tests, CslRecordSpec.tests])
