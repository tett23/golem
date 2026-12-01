module BibliographyNamesSpec (tests) where

import Data.Either (isLeft)
import Data.Text qualified as T
import Golem.Assemble.BibliographyNames
import Test.Tasty
import Test.Tasty.HUnit

initial :: InitialFormat
initial = either (error . show) id (parseInitialFormat "{i}.")

list :: NameListFormat
list = NameListFormat ", " " and " Nothing 1 " et al."

style :: NameFormat
style = NameFormat GivenFamily ", " True initial " " list

-- | No retained last names and no pair delimiter (root ADR 0495 I3).
plainExtras :: NameListExtras
plainExtras = NameListExtras 0 Nothing

name :: String -> String -> BibliographyName
name family given = PersonalName (fromString family) (fromString given)
  where
    fromString = \case "" -> Nothing; value -> Just (T.pack value)

tests :: TestTree
tests =
  testGroup
    "bibliography names"
    [ testCase "root ADR 0470 I6: editor labels distinguish one and three editors" $ do
        bibliographyEditorLabel ("ed.", "eds.") [name "Pavlenko" "Aneta"] @?= Just "ed."
        bibliographyEditorLabel ("ed.", "eds.") [name "A" "One", name "B" "Two", name "C" "Three"] @?= Just "eds.",
      testCase "root ADR 0470 I3: absent and empty editors have no label" $ do
        bibliographyEditorLabel ("ed.", "eds.") [] @?= Nothing
        bibliographyEditorLabel ("ed.", "eds.") [LiteralName "", name "" ""] @?= Nothing,
      testCase "root ADR 0470 I6, root ADR 0495 I3: IEEE author initials from the primary-source example" $
        formatBibliographyNamesWith plainExtras style [name "Chiampi" "M. M.", name "Zilberti" "L. L."] @?= "M. M. Chiampi and L. L. Zilberti",
      testCase "root ADR 0470 I6, root ADR 0495 I3: Vancouver author initials from the primary-source example" $ do
        let initials = either (error . show) id (parseInitialFormat "{i}")
            vancouver = style {nfOrder = FamilyGiven, nfPartDelimiter = " ", nfInitialFormat = initials, nfInitialDelimiter = "", nfList = list {nlLastDelimiter = ", "}}
        formatBibliographyNamesWith plainExtras vancouver [name "Halpern" "S. D.", name "Ubel" "P. A.", name "Caplan" "A. L."] @?= "Halpern SD, Ubel PA, Caplan AL",
      testCase "root ADR 0470 I2, root ADR 0495 I3: only the first name is family-given" $
        formatBibliographyNamesWith plainExtras style {nfOrder = FirstFamilyGiven, nfInitials = False, nfList = list {nlLastDelimiter = " & "}} [name "Heller" "Monica", name "Pavlenko" "Aneta", name "Teutsch-Dwyer" "Marya"] @?= "Heller, Monica, Aneta Pavlenko & Marya Teutsch-Dwyer",
      testCase "root ADR 0470 I2, root ADR 0495 I3: compact already-written initials are preserved" $
        formatBibliographyNamesWith plainExtras style [name "Chiampi" "M.M."] @?= "M. M. Chiampi",
      testCase "root ADR 0470 I2, root ADR 0495 I3: hyphens survive already-written initials" $
        formatBibliographyNamesWith plainExtras style [name "Smith" "J.-P."] @?= "J.-P. Smith",
      testCase "root ADR 0470 I2, root ADR 0495 I3: empty hyphen components do not create extra dots" $
        formatBibliographyNamesWith plainExtras style [name "Smith" "Jean--Pierre"] @?= "J.--P. Smith",
      testCase "root ADR 0470 I2, root ADR 0495 I3: literal names are not abbreviated or reordered" $
        formatBibliographyNamesWith plainExtras style [LiteralName "Research Team"] @?= "Research Team",
      testCase "root ADR 0470 I2, root ADR 0495 I3: missing name parts do not add separators" $ do
        formatBibliographyNamesWith plainExtras style {nfInitials = False} [name "Smith" ""] @?= "Smith"
        formatBibliographyNamesWith plainExtras style {nfInitials = False} [name "" "Ann"] @?= "Ann",
      testCase "root ADR 0470 I2, root ADR 0495 I3: short names use surnames and literal names" $
        formatShortNamesWith plainExtras list [name "Smith" "Ann", LiteralName "Team"] @?= "Smith and Team",
      testCase "root ADR 0470 I2, root ADR 0495 I3: an over-limit list uses the explicitly supplied omission suffix" $
        formatShortNamesWith plainExtras list {nlMax = Just 2, nlUseFirst = 1} [name "A" "One", name "B" "Two", name "C" "Three"] @?= "A et al.",
      testCase "root ADR 0470 I2, root ADR 0495 I3: exactly the maximum has no omission suffix" $
        formatShortNamesWith plainExtras list {nlMax = Just 2, nlUseFirst = 1} [name "A" "One", name "B" "Two"] @?= "A and B",
      testCase "root ADR 0470 I2, root ADR 0495 I3: an empty name list has no text" $
        formatBibliographyNamesWith plainExtras style [] @?= "",
      testCase "root ADR 0470 I2, root ADR 0495 I3: combining marks stay with the initial letter" $
        formatBibliographyNamesWith plainExtras style [PersonalName (Just "Smith") (Just "e\x0301\&mile")] @?= "E\x0301. Smith",
      testCase "root ADR 0470 I2, root ADR 0495 I3: hyphenated given names retain their hyphen" $
        formatBibliographyNamesWith plainExtras style [name "Smith" "Jean-Pierre"] @?= "J.-P. Smith",
      testCase "root ADR 0470 I2, root ADR 0495 I3: an initial preserves an extended grapheme cluster" $
        formatBibliographyNamesWith plainExtras style [PersonalName (Just "Smith") (Just "👨\x200D\&👩\x200D\&👧\x200D\&👦 Family")] @?= "👨\x200D\&👩\x200D\&👧\x200D\&👦. F. Smith",
      testCase "root ADR 0470 I2, root ADR 0495 I3: escaped braces remain literal in initial-format" $ do
        let brackets = either (error . show) id (parseInitialFormat "\\{{i}\\}")
        formatBibliographyNamesWith plainExtras style {nfInitialFormat = brackets} [name "Smith" "John"] @?= "{J} Smith",
      testCase "root ADR 0470 I7: initial-format rejects unknown names and number notations" $
        mapM_ (\source -> assertBool (show source) (isLeft (parseInitialFormat source))) ["{name}", "{i:kanji}", "{i", "{}"]
    ]
