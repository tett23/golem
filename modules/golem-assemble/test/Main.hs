module Main (main) where

import AssembleSpec qualified
import Bibliography0475Spec qualified
import Bibliography0487Spec qualified
import BibliographyCitationsSpec qualified
import BibliographyNoteContextSpec qualified
import BibliographyNoteTableSpec qualified
import BibliographyNotesSpec qualified
import BibliographyRangesSpec qualified
import BibliographySortSpec qualified
import BibliographyStyleSpec qualified
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import IndexMarkupSpec qualified
import IndexSpec qualified
import ListMarkersSpec qualified
import PageReferencesSpec qualified
import PartSpec qualified
import RefFormSpec qualified
import SamePlaceSpec qualified
import TableNumberSpec qualified
import Test.Tasty
import TitleCopiesSpec qualified
import TocSpec qualified
import WriterNotesSpec qualified

main :: IO ()
main = enterPackageDirectory >> defaultMain (testGroup "golem-assemble" [WriterNotesSpec.tests, TitleCopiesSpec.tests, BibliographyCitationsSpec.tests, BibliographyNotesSpec.tests, BibliographyNoteContextSpec.tests, BibliographyNoteTableSpec.tests, Bibliography0475Spec.tests, Bibliography0487Spec.tests, BibliographyRangesSpec.tests, BibliographySortSpec.tests, BibliographyStyleSpec.tests, AssembleSpec.tests, IndexMarkupSpec.tests, IndexSpec.tests, ListMarkersSpec.tests, PageReferencesSpec.tests, PartSpec.tests, RefFormSpec.tests, SamePlaceSpec.tests, TableNumberSpec.tests, TocSpec.tests])
